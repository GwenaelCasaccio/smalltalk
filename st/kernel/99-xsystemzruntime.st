"Smalltalk système, étape 5 (#305) : modules du runtime migrés du Lisp.

 Chaque module est le source d'un module du Smalltalk système (traduit à l'origine du Lisp, relu
 et typé à la main). SysRuntime compiler le compile et l'installe ; SysRuntime objectText écrit l'objet
 de l'amorçage (st/boot/runtime.sysobj), qui sert le runtime.

 Depuis l'étape 6, les modules sont compilés à la construction (objet de l'amorçage) et servent le
 runtime à la place de leur Lisp ; depuis l'étape 10h-4b-2, rien ne compare plus un module à sa source
 Lisp : l'objet est la référence.

 Les accesseurs de la disposition des objets (oop-size, oop-byte-at…) sont recopiés dans un
 module qui les emploie, sans <lisp:> : le Lisp garde les siens pour ses appelants, le module les
 inline comme le Lisp le faisait."

Object subclass: SysRuntime [
  "noms des modules migrés, dans l'ordre de leur activation"
  "objet de l'amorçage : tous les modules compilés, symboliques (SysCompiler>>writeObjectOf:named:on:) ;
   le même texte, octet pour octet, que le runtime qui le produit ait été construit avec ou sans lui"
  SysRuntime class >> objectText [ ^self objectTextJobs: 1 ]
  "le même texte, les modules répartis dans n VM enfants (st/boot/regen.sh, #442) : chaque module
   est compilé à part (son propre SysCompiler, la base analysée par lui), les sections sont remises
   dans l'ordre des modules ; partage et copies du système de KernelObject"
  SysRuntime class >> objectTextJobs: n [
    | w sections |
    sections := Dictionary new.
    n <= 1
      ifTrue: [self moduleNames do: [:m | sections at: m put: (self moduleObjectOf: m)]]
      ifFalse: [
        (KernelObject evaluate: 'SysRuntime moduleObjectsOf: '
            parts: (KernelObject names: self moduleNames parts: n weights: [:m | (self sourceOf: m) size])) do: [:part |
          1 to: part size by: 2 do: [:i | sections at: (part at: i) asSymbol put: (part at: i + 1)]]].
    w := WriteStream on: String new.
    w nextPutAll: 'sysobj 2'; nl.
    w nextPutAll: self globalsSource.
    self moduleNames do: [:m | w nextPutAll: (sections at: m)].
    ^w contents
  ]
  "section d'un module dans l'objet de l'amorçage"
  SysRuntime class >> moduleObjectOf: aModuleName [
    | w |
    w := WriteStream on: String new.
    SysCompiler new writeObjectOf: (self sourceOf: aModuleName) named: aModuleName on: w.
    ^w contents
  ]
  "sections des modules nommés (nom, texte, nom, texte…, que Wire copie), pour une part faite dans une
   VM enfant"
  SysRuntime class >> moduleObjectsOf: names [
    | r |
    r := OrderedCollection new.
    names do: [:m | r add: m asString; add: (self moduleObjectOf: m)].
    ^r asArray
  ]
  "le runtime a été construit avec l'objet de l'amorçage (toujours depuis l'étape 10h-7)"
  SysRuntime class >> isBooted [ ^LispEnvironment runtime fileNames anySatisfy: [:n | n startsWith: 'boot/'] ]
  SysRuntime class >> moduleNames [ ^#(#SysRtUnicode #SysRtNumbers #SysRtDbCodec #SysRtVerify #SysRtPrims #SysRtScreen #SysRtStats #SysRtFuzz #SysRtImage #SysRtKernel #SysRtObject #SysRtReflect #SysRtWorld #SysRtSched #SysRtInterp #SysRtJit #SysRtGc #SysRtMisc #SysRtBase #SysRtAsm #SysRtDebug #SysRtCli #SysRtInit) ]
  "sources des modules retirées de l'image (page web : son tas de 32 Mo, 99-zzwarmup.st) ; retrait brut,
   sans historique ni journal ; le runtime n'en a pas besoin (objet de l'amorçage déjà compilé, invariants rompus par une table et le
   Lisp d'origine) : seuls les outils (mise à jour, navigateur, régénération) le disent"
  SysRuntime class >> discardSources [
    | sels |
    sels := self class selectors select: [:s | (s endsWith: 'Source') and: [s numArgs = 0]].
    sels do: [:s | self class primRemoveSelector: s]
  ]
  SysRuntime class >> hasSources [ ^self respondsTo: #unicodeSource ]
  SysRuntime class >> sourceOf: aModuleName [
    self hasSources ifFalse: [^SysCompileError new signal: 'sources des modules du runtime absentes de cette image (page web)'].
    aModuleName = #SysRtUnicode ifTrue: [^self unicodeSource].
    aModuleName = #SysRtNumbers ifTrue: [^self numbersSource].
    aModuleName = #SysRtDbCodec ifTrue: [^self dbcodecSource].
    aModuleName = #SysRtVerify ifTrue: [^self verifySource].
    aModuleName = #SysRtPrims ifTrue: [^self primsSource].
    aModuleName = #SysRtScreen ifTrue: [^self screenSource].
    aModuleName = #SysRtStats ifTrue: [^self statsSource].
    aModuleName = #SysRtFuzz ifTrue: [^self fuzzSource].
    aModuleName = #SysRtImage ifTrue: [^self imageSource].
    aModuleName = #SysRtKernel ifTrue: [^self kernelSource].
    aModuleName = #SysRtObject ifTrue: [^self objectSource].
    aModuleName = #SysRtReflect ifTrue: [^self reflectSource].
    aModuleName = #SysRtWorld ifTrue: [^self worldSource].
    aModuleName = #SysRtSched ifTrue: [^self schedSource].
    aModuleName = #SysRtInterp ifTrue: [^self interpSource].
    aModuleName = #SysRtJit ifTrue: [^self jitSource].
    aModuleName = #SysRtGc ifTrue: [^self gcSource].
    aModuleName = #SysRtMisc ifTrue: [^self miscSource].
    aModuleName = #SysRtBase ifTrue: [^self baseSource].
    aModuleName = #SysRtAsm ifTrue: [^self asmSource].
    aModuleName = #SysRtDebug ifTrue: [^self debugSource].
    aModuleName = #SysRtCli ifTrue: [^self cliSource].
    aModuleName = #SysRtInit ifTrue: [^self initSource].
    ^SysCompileError new signal: 'module du runtime inconnu : ' , aModuleName
  ]
  "invariants du runtime (17-invariants.lisp) dont dépend le code des modules : invariant -> noms des
   fonctions qui emploient sa valeur pliée (<invariant:>), directement ou par inlining. Vérifié par
   SysRuntimeTest>>testInvariantDependentsAreDeclared, qui donne la liste à écrire"
  SysRuntime class >> invariantDependents [
    ^#(#('inv-no-profiler' #('activate!' 'prof-counting?' 'run-prim9!' 'send!' 'special-fast!' 'special-inline!' 'stjit-activate!' 'stjit-send!' 'stjit-special!'))
       #('inv-no-stepping' #('activate!' 'ctx-cache!' 'do-return!' 'special-fast!' 'special-inline!' 'step-prim!' 'stepping?' 'stjit-special!')))
  ]
  SysRuntime class >> invariantDependentsOf: aGlobal [
    self invariantDependents do: [:p | p first = aGlobal ifTrue: [^p last]].
    ^#()
  ]
  "rompt l'invariant aGlobal (rang k pour invariant-break!) : le fait écrit à 0, puis l'entrée de chaque
   fonction qui en dépendait (names) renvoyée à sa version désoptimisée, compilée d'avance dans l'objet
   de l'amorçage sans le pli (nom@deopt, SysCompiler>>writeObjectOf:named:on:) : rien n'est compilé,
   ce qui marche aussi sans les sources des modules (page web) ; la boucle de l'interpréteur est
   relancée (épique #299, étape 10h-4a)"
  SysRuntime class >> breakInvariant: aGlobal index: k dependents: names [
    | env |
    env := LispEnvironment runtime.
    env call: 'invariant-break!' with: k.
    names do: [:n | | f g |
      f := env functionNamed: n.
      g := env functionNamed: n , SysCompiler deoptSuffix.
      (f isNil or: [g isNil]) ifTrue: [^SysCompileError new signal: 'version désoptimisée absente : ' , n].
      env instructionAt: f entry put: {SysCompiler opcodes at: #jump. g entry. 0}].
    env reset.
    env call: 'run-retune!'
  ]
  "la même table, calculée en compilant les modules (lent : pour le test)"
  SysRuntime class >> computedInvariantDependents [
    | d |
    d := Dictionary new.
    "seuls les modules qui déclarent un invariant (un module n'inline pas les fonctions d'un autre)"
    (self moduleNames select: [:m | (self sourceOf: m) includesSubstring: '<invariant:']) do: [:m | | c |
      c := SysCompiler new.
      c compile: (self sourceOf: m) named: m.
      c invariantDependents keysAndValuesDo: [:k :v | (d at: k ifAbsentPut: [SortedCollection new]) addAll: v]].
    ^((d keys asSortedCollection: [:a :b | a <= b]) collect: [:k | {k. (d at: k) asArray}]) asArray
  ]
  "un compilateur qui a installé les modules (pour en changer le mode)"
  SysRuntime class >> compiler [
    | c |
    c := SysCompiler new.
    self moduleNames do: [:m | c load: (self sourceOf: m) named: m].
    ^c
  ]
  "50-float.lisp et 51-largeint.lisp : flottants (primitives du groupe 11), grands entiers ; lg-prim!
   ajoutée à l''étape 10a (#310 : Lisp call: prend maintenant 6 arguments)"
  SysRuntime class >> numbersSource [ ^'SysModule subclass: SysRtNumbers [
  SysRtNumbers class >> isBoxedFloat: o [
    <lisp: ''boxed-float?''>
    <arg: #o type: ''Oop''>
    ^(self isPtr: o) and: [(Memory at: o) = (Lisp at: ''cls-boxedfloat'')]
  ]
  SysRtNumbers class >> isFloatValue: o [
    <lisp: ''float-value?''>
    <arg: #o type: ''Oop''>
    ^(self isFloat: o) or: [self isBoxedFloat: o]
  ]
  SysRtNumbers class >> floatBits: o [
    <lisp: ''float-bits''>
    <arg: #o type: ''Oop''>
    (self isFloat: o) ifTrue: [^self floatImmBits: o].
    ^Memory at: o + 24
  ]
  SysRtNumbers class >> numBits: o [
    <lisp: ''num-bits''>
    <arg: #o type: ''Oop''>
    Lisp at: ''fl-ok'' put: 1.
    (self isInt: o) ifTrue: [^Float fromInteger: (self intVal: o)].
    (self isFloatValue: o) ifTrue: [^self floatBits: o].
    Lisp at: ''fl-ok'' put: 0.
    ^0
  ]
  SysRtNumbers class >> stFloat: w0 [
    <lisp: ''st-float''>
    <returns: ''Oop''>
    | w b |
    w := self floatCanon: w0.
    (self isFloatImmOk: w) ifTrue: [^(self floatImm: w) as: ''Oop''].
    Lisp call: ''gc-ensure!'' with: 32.
    b := Lisp call: ''new-sized'' with: (Lisp at: ''cls-boxedfloat'') with: 1.
    Memory at: b + 24 put: w.
    Lisp call: ''freeze!'' with: b.
    ^b as: ''Oop''
  ]
  SysRtNumbers class >> flTwo62 [
    <lisp: ''fl-two62!''>
    (Lisp at: ''fl-two62'') = 0 ifTrue: [Lisp at: ''fl-two62'' put: (Float fromInteger: 4611686018427387904)].
    ^(Lisp at: ''fl-two62'')
  ]
  SysRtNumbers class >> isFlIntOk: w [
    <lisp: ''fl-int-ok?''>
    ^(Float less: w than: (self flTwo62)) and: [Float lessOrEqual: (Float negated: (self flTwo62)) than: w]
  ]
  SysRtNumbers class >> flText: w [
    <lisp: ''fl-text!''>
    | p n i dot word e c |
    (Lisp at: ''fl-buf'') = 0 ifTrue: [Lisp at: ''fl-buf'' put: (SysRtBase xmalloc: 48)].
    p := (Lisp at: ''fl-buf'') + 8.
    n := Float print: w into: (Lisp at: ''fl-buf'') + 8.
    i := 0.
    dot := 0.
    word := 0.
    e := -1.
    [i < n] whileTrue: [c := Memory u8At: p + i. c = 46 ifTrue: [dot := 1] ifFalse: [c = 101 ifTrue: [e < 0 ifTrue: [e := i]] ifFalse: [(c = 105 or: [c = 78]) ifTrue: [word := 1]]]. i := i + 1].
    (dot or: [word]) ifTrue: [^n].
    e >= 0 ifTrue: [Memory copyTo: (p + e) + 2 from: p + e count: n - e. Memory u8At: p + e put: 46. Memory u8At: (p + e) + 1 put: 48. ^n + 2].
    Memory u8At: p + n put: 46.
    Memory u8At: (p + n) + 1 put: 48.
    ^n + 2
  ]
  SysRtNumbers class >> flHash: w [
    <lisp: ''fl-hash''>
    <returns: ''Oop''>
    ((self isFlIntOk: w) and: [Float equal: (Float math: 13 of: w) to: w]) ifTrue: [^self stInt: (Float truncated: w)].
    ((Float equal: (Float math: 13 of: w) to: w) and: [Float equal: (Float subtract: w from: w) to: (Float fromInteger: 0)]) ifTrue: [^0 as: ''Oop''].
    ^self stInt: ((w bitXor: (w >>> 29)) bitAnd: 1073741823)
  ]
  SysRtNumbers class >> runPrim11: n argc: argc [
    <lisp: ''run-prim11!''>
    | r a x y r2 r3 r4 k s r5 k2 s2 w r6 k3 a2 x2 y2 r7 h |
    n caseOf: {[#(320 321 322 323 324 325 326 327 328 329)] -> [r := self arg: argc i: 0. a := self arg: argc i: 1. (self isFloatValue: r) not ifTrue: [^0]. x := self floatBits: r. y := self numBits: a. (Lisp at: ''fl-ok'') not ifTrue: [^0]. n = 320 ifTrue: [^self primReturn: argc v: (self stFloat: (Float add: x to: y))]. n = 321 ifTrue: [^self primReturn: argc v: (self stFloat: (Float subtract: y from: x))]. n = 322 ifTrue: [^self primReturn: argc v: (self stFloat: (Float multiply: x by: y))]. n = 323 ifTrue: [^self primReturn: argc v: (self stFloat: (Float divide: x by: y))]. n = 324 ifTrue: [^self primReturn: argc v: (self stBool: (Float less: x than: y))]. n = 325 ifTrue: [^self primReturn: argc v: (self stBool: (Float less: y than: x))]. n = 326 ifTrue: [^self primReturn: argc v: (self stBool: (Float lessOrEqual: x than: y))]. n = 327 ifTrue: [^self primReturn: argc v: (self stBool: (Float lessOrEqual: y than: x))]. n = 328 ifTrue: [^self primReturn: argc v: (self stBool: (Float equal: x to: y))]. ^self primReturn: argc v: (self stBool: (Float equal: x to: y) not)]. [330] -> [r2 := self arg: argc i: 0. ((self isFloatValue: r2) and: [self isFlIntOk: (self floatBits: r2)]) ifTrue: [^self primReturn: argc v: (self stInt: (Float truncated: (self floatBits: r2)))]. ^0]. [331] -> [r3 := self arg: argc i: 0. (self isInt: r3) ifTrue: [^self primReturn: argc v: (self stFloat: (Float fromInteger: (self intVal: r3)))]. ^0]. [332] -> [r4 := self arg: argc i: 0. (self isFloatValue: r4) ifTrue: [k := self flText: (self floatBits: r4). Lisp call: ''gc-ensure!'' with: 32 + k. s := Lisp call: ''oop-alloc'' with: (Lisp at: ''cls-string'') with: self fmtBytes with: k. SysRtBase memcpy: s + 24 src: (Lisp at: ''fl-buf'') + 8 n: k. ^self primReturn: argc v: s]. ^0]. [333] -> [r5 := self arg: argc i: 0. k2 := self arg: argc i: 1. ((self isFloatValue: r5) and: [(self isInt: k2) and: [((self intVal: k2) >= 0) and: [(self intVal: k2) <= 13]]]) ifTrue: [^self primReturn: argc v: (self stFloat: (Float math: (self intVal: k2) of: (self floatBits: r5)))]. ^0]. [334] -> [s2 := self arg: argc i: 1. (self isBytesObj: s2) ifTrue: [w := Float read: s2 + 24 count: (self oopSize: s2). ^self primReturn: argc v: (w = -1 ifTrue: [(Lisp at: ''st-nil'')] ifFalse: [self stFloat: w])]. ^0]. [335] -> [r6 := self arg: argc i: 0. k3 := self arg: argc i: 1. a2 := self arg: argc i: 2. ((self isFloatValue: r6) and: [(self isInt: k3) and: [((self intVal: k3) >= 0) and: [(self intVal: k3) <= 2]]]) ifTrue: [x2 := self floatBits: r6. y2 := self numBits: a2. (Lisp at: ''fl-ok'') ifTrue: [^self primReturn: argc v: (self stFloat: (Float binary: (self intVal: k3) of: x2 and: y2))]. ^0]. ^0]. [336] -> [r7 := self arg: argc i: 0. (self isFloatValue: r7) ifTrue: [h := self flHash: (self floatBits: r7). h ifTrue: [^self primReturn: argc v: h]. ^0]. ^0]. [#(337 338 339 340 341)] -> [^Lisp call: ''lg-prim!'' with: n with: argc]} otherwise: [^(Lisp at: ''prim-unknown'')]
  ]
  SysRtNumbers class >> lgEnsure: n [
    <lisp: ''lg-ensure!''>
    | c |
    (n + 16) > (Lisp at: ''lg-cap'') ifTrue: [c := self max: 2 * (Lisp at: ''lg-cap'') b: n + 1024. Lisp at: ''lg-a'' put: (SysRtBase xmalloc: c + 16). Lisp at: ''lg-b'' put: (SysRtBase xmalloc: c + 16). Lisp at: ''lg-q'' put: (SysRtBase xmalloc: c + 16). Lisp at: ''lg-r'' put: (SysRtBase xmalloc: (2 * c) + 16). Lisp at: ''lg-cap'' put: c. ^0].
    ^0
  ]
  SysRtNumbers class >> isLarge: o [
    <lisp: ''large?''>
    <arg: #o type: ''Oop''>
    | c |
    ^(self isPtr: o) and: [c := Memory at: o. c = (Lisp at: ''cls-lpi'') or: [c = (Lisp at: ''cls-lni'')]]
  ]
  SysRtNumbers class >> isLgInt: o [
    <lisp: ''lg-int?''>
    <arg: #o type: ''Oop''>
    ^(self isInt: o) or: [self isLarge: o]
  ]
  SysRtNumbers class >> isLgNeg: o [
    <lisp: ''lg-neg?''>
    <arg: #o type: ''Oop''>
    (self isInt: o) ifTrue: [^(self intVal: o) < 0].
    ^(Memory at: o) = (Lisp at: ''cls-lni'')
  ]
  SysRtNumbers class >> lgSize: o [
    <lisp: ''lg-size''>
    <arg: #o type: ''Oop''>
    (self isInt: o) ifTrue: [^8].
    ^self oopSize: o
  ]
  SysRtNumbers class >> lgLoad: o buf: buf [
    <lisp: ''lg-load!''>
    <arg: #o type: ''Oop''>
    | v n n2 |
    (self isInt: o) ifTrue: [v := self intVal: o. n := 0. v < 0 ifTrue: [v := 0 - v]. [v > 0] whileTrue: [Memory u8At: buf + n put: (v bitAnd: 255). v := v >> 8. n := n + 1]. ^n].
    n2 := self oopSize: o.
    Memory copyTo: buf from: o + 24 count: n2.
    ^self lgTrim: buf n: n2
  ]
  SysRtNumbers class >> lgTrim: buf n: n [
    <lisp: ''lg-trim''>
    | n2 |
    n2 := n.
    [n2 > 0 and: [(Memory u8At: buf + (n2 - 1)) = 0]] whileTrue: [n2 := n2 - 1].
    ^n2
  ]
  SysRtNumbers class >> isLgSmall: buf n: n neg: neg [
    <lisp: ''lg-small?''>
    | i z |
    ^n < 8 or: [n = 8 and: [(Memory u8At: buf + 7) < 64 or: [neg and: [((Memory u8At: buf + 7) = 64) and: [i := 0. z := 1. [i < 7] whileTrue: [(Memory u8At: buf + i) ~= 0 ifTrue: [z := 0]. i := i + 1]. z]]]]]
  ]
  SysRtNumbers class >> lgSmallVal: buf n: n neg: neg [
    <lisp: ''lg-small-val''>
    | v i |
    v := 0.
    i := n - 1.
    [i >= 0] whileTrue: [v := neg ifTrue: [(v * 256) - (Memory u8At: buf + i)] ifFalse: [(v * 256) + (Memory u8At: buf + i)]. i := i - 1].
    ^v
  ]
  SysRtNumbers class >> lgMake: buf n: n neg: neg [
    <lisp: ''lg-make''>
    <returns: ''Oop''>
    | m o |
    m := self lgTrim: buf n: n.
    (self isLgSmall: buf n: m neg: neg) ifTrue: [^(self stInt: (self lgSmallVal: buf n: m neg: neg)) as: ''Oop''].
    m > (Lisp at: ''lg-max'') ifTrue: [^0 as: ''Oop''].
    o := Lisp call: ''new-sized'' with: (neg ifTrue: [(Lisp at: ''cls-lni'')] ifFalse: [(Lisp at: ''cls-lpi'')]) with: m.
    SysRtBase memcpy: o + 24 src: buf n: m.
    Lisp call: ''freeze!'' with: o.
    ^o as: ''Oop''
  ]
  SysRtNumbers class >> lgRoom: n [
    <lisp: ''lg-room''>
    ^48 + n
  ]
  SysRtNumbers class >> lgResult: buf n: n neg: neg [
    <lisp: ''lg-result''>
    <returns: ''Oop''>
    n > (Lisp at: ''lg-max'') ifTrue: [^0 as: ''Oop''].
    Lisp call: ''gc-ensure!'' with: (self lgRoom: n).
    ^self lgMake: buf n: n neg: neg
  ]
  SysRtNumbers class >> lgPad: a na: na [
    <lisp: ''lg-pad!''>
    Memory u8At: a + na put: 0.
    Memory u8At: a + (na + 1) put: 0.
    Memory u8At: a + (na + 2) put: 0.
    ^Memory u8At: a + (na + 3) put: 0
  ]
  SysRtNumbers class >> lgAdd: a na: na b: b nb: nb r: r [
    <lisp: ''lg-add!''>
    | n i c s |
    self lgPad: a na: na.
    self lgPad: b na: nb.
    n := self max: na b: nb.
    i := 0.
    c := 0.
    [i < n] whileTrue: [s := (c + (i < na ifTrue: [Memory u32At: a + i] ifFalse: [0])) + (i < nb ifTrue: [Memory u32At: b + i] ifFalse: [0]). Memory u32At: r + i put: (s bitAnd: 4294967295). c := s >> 32. i := i + 4].
    Memory u32At: r + i put: c.
    ^self lgTrim: r n: i + 1
  ]
  SysRtNumbers class >> lgSub: a na: na b: b nb: nb r: r [
    <lisp: ''lg-sub!''>
    | i br s |
    self lgPad: a na: na.
    self lgPad: b na: nb.
    i := 0.
    br := 0.
    [i < na] whileTrue: [s := ((Memory u32At: a + i) - (i < nb ifTrue: [Memory u32At: b + i] ifFalse: [0])) - br. s < 0 ifTrue: [s := s + 4294967296. br := 1] ifFalse: [br := 0]. Memory u32At: r + i put: s. i := i + 4].
    ^na
  ]
  SysRtNumbers class >> lgCmp: a na: na b: b nb: nb [
    <lisp: ''lg-cmp''>
    | i r x y |
    na ~= nb ifTrue: [na < nb ifTrue: [^-1]. ^1].
    i := na - 1.
    r := 0.
    [r = 0 and: [i >= 0]] whileTrue: [x := Memory u8At: a + i. y := Memory u8At: b + i. x ~= y ifTrue: [r := x < y ifTrue: [-1] ifFalse: [1]]. i := i - 1].
    ^r
  ]
  SysRtNumbers class >> lgMul: a na: na b: b nb: nb r: r [
    <lisp: ''lg-mul!''>
    | ae be ap p x q bp c t |
    Memory u8At: a + na put: 0.
    Memory u8At: b + nb put: 0.
    ae := a + (2 * ((na + 1) quo: 2)).
    be := b + (2 * ((nb + 1) quo: 2)).
    ap := a.
    p := r.
    Memory fill: r words: ((na + nb) quo: 8) + 2 with: 0.
    [ap < ae] whileTrue: [x := Memory u16At: ap. x ~= 0 ifTrue: [q := p. bp := b. c := 0. [bp < be] whileTrue: [t := ((Memory u16At: q) + (x * (Memory u16At: bp))) + c. Memory u16At: q put: (t bitAnd: 65535). c := t >> 16. q := q + 2. bp := bp + 2]. Memory u16At: q put: c]. ap := ap + 2. p := p + 2].
    ^na + nb
  ]
  SysRtNumbers class >> lgMulCost: na nb: nb [
    <lisp: ''lg-mul-cost''>
    ^((na + 1) quo: 2) * ((nb + 1) quo: 2)
  ]
  SysRtNumbers class >> lgDivmod: a na: na b: b nb: nb [
    <lisp: ''lg-divmod!''>
    | d rem i cur qd n |
    na < nb ifTrue: [Lisp at: ''lg-qn'' put: 0. Memory copyTo: (Lisp at: ''lg-r'') from: a count: na. Lisp at: ''lg-rn'' put: na. ^0].
    nb <= 6 ifTrue: [d := self lgSmallVal: b n: nb neg: 0. rem := 0. i := na - 1. [i >= 0] whileTrue: [cur := (rem * 256) + (Memory u8At: a + i). qd := cur quo: d. Memory u8At: (Lisp at: ''lg-q'') + i put: qd. rem := cur - (qd * d). i := i - 1]. Lisp at: ''lg-qn'' put: na. n := 0. [rem > 0] whileTrue: [Memory u8At: (Lisp at: ''lg-r'') + n put: (rem bitAnd: 255). rem := rem >> 8. n := n + 1]. Lisp at: ''lg-rn'' put: n. ^0].
    ^self lgKnuth: a na: na v: b nb: nb
  ]
  SysRtNumbers class >> h16: p i: i [
    <lisp: ''h16''>
    ^Memory u16At: p + (2 * i)
  ]
  SysRtNumbers class >> h16: p i: i x: x [
    <lisp: ''h16!''>
    ^Memory u16At: p + (2 * i) put: x
  ]
  SysRtNumbers class >> lgKnuth: u na: na v: v nb: nb [
    <lisp: ''lg-knuth!''>
    | m n s t i i2 j v1 v2 num qhat go rhat up vp ve carry br p d d2 k c sm i3 |
    Memory u8At: u + na put: 0.
    Memory u8At: u + (na + 1) put: 0.
    Memory u8At: u + (na + 2) put: 0.
    Memory u8At: u + (na + 3) put: 0.
    Memory u8At: v + nb put: 0.
    m := (na + 1) quo: 2.
    n := (nb + 1) quo: 2.
    s := 0.
    t := self h16: v i: n - 1.
    [t < 32768] whileTrue: [t := t * 2. s := s + 1].
    i := n - 1.
    [i > 0] whileTrue: [self h16: v i: i x: ((((self h16: v i: i) << s) bitOr: ((self h16: v i: i - 1) >> (16 - s))) bitAnd: 65535). i := i - 1].
    self h16: v i: 0 x: (((self h16: v i: 0) << s) bitAnd: 65535).
    self h16: u i: m x: (self h16: u i: m - 1) >> (16 - s).
    i2 := m - 1.
    [i2 > 0] whileTrue: [self h16: u i: i2 x: ((((self h16: u i: i2) << s) bitOr: ((self h16: u i: i2 - 1) >> (16 - s))) bitAnd: 65535). i2 := i2 - 1].
    self h16: u i: 0 x: (((self h16: u i: 0) << s) bitAnd: 65535).
    j := m - n.
    v1 := self h16: v i: n - 1.
    v2 := self h16: v i: n - 2.
    Lisp at: ''lg-qn'' put: 2 * (j + 1).
    [j >= 0] whileTrue: [num := ((self h16: u i: j + n) * 65536) + (self h16: u i: (j + n) + -1). qhat := num quo: v1. go := 1. rhat := num - (qhat * v1). [go] whileTrue: [(qhat >= 65536 or: [(qhat * v2) > ((rhat * 65536) + (self h16: u i: (j + n) + -2))]) ifTrue: [qhat := qhat - 1. rhat := rhat + v1. rhat >= 65536 ifTrue: [go := 0]] ifFalse: [go := 0]]. up := u + (2 * j). vp := v. ve := v + (2 * n). carry := 0. br := 0. [vp < ve] whileTrue: [p := (qhat * (Memory u16At: vp)) + carry. carry := p >> 16. d := ((Memory u16At: up) - (p bitAnd: 65535)) - br. d < 0 ifTrue: [d := d + 65536. br := 1] ifFalse: [br := 0]. Memory u16At: up put: d. up := up + 2. vp := vp + 2]. d2 := ((Memory u16At: up) - carry) - br. d2 < 0 ifTrue: [k := 0. c := 0. Memory u16At: up put: ((d2 + 65536) bitAnd: 65535). qhat := qhat - 1. [k < n] whileTrue: [sm := ((self h16: u i: k + j) + (self h16: v i: k)) + c. self h16: u i: k + j x: (sm bitAnd: 65535). c := sm >> 16. k := k + 1]. self h16: u i: j + n x: (((self h16: u i: j + n) + c) bitAnd: 65535)] ifFalse: [Memory u16At: up put: d2]. self h16: (Lisp at: ''lg-q'') i: j x: qhat. j := j - 1].
    i3 := 0.
    [i3 < (n - 1)] whileTrue: [self h16: (Lisp at: ''lg-r'') i: i3 x: ((((self h16: u i: i3) >> s) bitOr: ((self h16: u i: i3 + 1) << (16 - s))) bitAnd: 65535). i3 := i3 + 1].
    self h16: (Lisp at: ''lg-r'') i: n - 1 x: (self h16: u i: n - 1) >> s.
    Lisp at: ''lg-rn'' put: 2 * n
  ]
  SysRtNumbers class >> isLgDivTooLong: na nb: nb [
    <lisp: ''lg-div-too-long?''>
    | n |
    n := (nb + 1) quo: 2.
    ^nb > 6 and: [((((na + 1) quo: 2) - n) + 1) > (self max: 2 b: ((Lisp at: ''lg-div-work'') quo: n))]
  ]
  SysRtNumbers class >> lgChunkDigits: base [
    <lisp: ''lg-chunk-digits''>
    | c p |
    c := 0.
    p := 1.
    [(p * base) < 140737488355328] whileTrue: [p := p * base. c := c + 1].
    ^c
  ]
  SysRtNumbers class >> lgPow: base c: c [
    <lisp: ''lg-pow''>
    | c2 p |
    c2 := c.
    p := 1.
    [c2 > 0] whileTrue: [p := p * base. c2 := c2 - 1].
    ^p
  ]
  SysRtNumbers class >> lgMulAdd: a n: n m: m d: d [
    <lisp: ''lg-mul-add!''>
    | n2 k c t |
    n2 := n.
    k := 0.
    c := d.
    [k < n2] whileTrue: [t := ((Memory u8At: a + k) * m) + c. Memory u8At: a + k put: (t bitAnd: 255). c := t >> 8. k := k + 1].
    [c > 0] whileTrue: [Memory u8At: a + n2 put: (c bitAnd: 255). c := c >> 8. n2 := n2 + 1].
    ^n2
  ]
  SysRtNumbers class >> lgParse: s len: len base: base [
    <lisp: ''lg-parse!''>
    | i n ok c acc k d |
    self lgEnsure: len.
    Lisp at: ''lg-pneg'' put: 0.
    i := 0.
    n := 0.
    ok := 1.
    c := self lgChunkDigits: base.
    acc := 0.
    k := 0.
    (len > 0 and: [(Memory u8At: s + 0) = 45]) ifTrue: [Lisp at: ''lg-pneg'' put: 1. i := 1].
    i >= len ifTrue: [ok := 0].
    [ok and: [i < len]] whileTrue: [d := SysRtBase digitValue: (Memory u8At: s + i). d >= base ifTrue: [ok := 0] ifFalse: [acc := (acc * base) + d. k := k + 1. k = c ifTrue: [n := self lgMulAdd: (Lisp at: ''lg-a'') n: n m: (self lgPow: base c: c) d: acc. acc := 0. k := 0]]. i := i + 1].
    k > 0 ifTrue: [n := self lgMulAdd: (Lisp at: ''lg-a'') n: n m: (self lgPow: base c: k) d: acc].
    ok ifTrue: [^n].
    ^-1
  ]
  SysRtNumbers class >> lgDigits: n base: base [
    <lisp: ''lg-digits!''>
    | n2 k c d rem i cur qd j x |
    n2 := n.
    k := 0.
    c := self lgChunkDigits: base.
    d := self lgPow: base c: c.
    [n2 > 0] whileTrue: [rem := 0. i := n2 - 1. [i >= 0] whileTrue: [cur := (rem * 256) + (Memory u8At: (Lisp at: ''lg-a'') + i). qd := cur quo: d. Memory u8At: (Lisp at: ''lg-a'') + i put: qd. rem := cur - (qd * d). i := i - 1]. j := 0. [j < c] whileTrue: [x := rem - ((rem quo: base) * base). Memory u8At: (Lisp at: ''lg-r'') + k put: (x < 10 ifTrue: [48 + x] ifFalse: [55 + x]). rem := rem quo: base. k := k + 1. j := j + 1]. n2 := self lgTrim: (Lisp at: ''lg-a'') n: n2].
    [k > 1 and: [(Memory u8At: (Lisp at: ''lg-r'') + (k - 1)) = 48]] whileTrue: [k := k - 1].
    k = 0 ifTrue: [Memory u8At: (Lisp at: ''lg-r'') + 0 put: 48. k := 1].
    ^k
  ]
  SysRtNumbers class >> lgPutText: sb text: text base: base [
    <lisp: ''lg-put-text!''>
    | n neg k |
    self lgEnsure: 8 * ((SysRtBase strlen: text) + 2).
    n := self lgParse: text len: (SysRtBase strlen: text) base: base.
    neg := (Lisp at: ''lg-pneg'').
    k := self lgDigits: n base: 10.
    neg ifTrue: [SysRtBase sbPutc: sb c: 45].
    [k > 0] whileTrue: [k := k - 1. SysRtBase sbPutc: sb c: (Memory u8At: (Lisp at: ''lg-r'') + k)]
  ]
  SysRtNumbers class >> lgLiteral: text base: base [
    <lisp: ''lg-literal''>
    <returns: ''Oop''>
    | n |
    n := self lgParse: text len: (SysRtBase strlen: text) base: base.
    ^self lgMake: (Lisp at: ''lg-a'') n: n neg: (Lisp at: ''lg-pneg'')
  ]
  SysRtNumbers class >> lgLiteralRoom: text [
    <lisp: ''lg-literal-room''>
    ^self lgRoom: (SysRtBase strlen: text)
  ]
  SysRtNumbers class >> lgPrintString: o base: base [
    <lisp: ''lg-print-string''>
    <arg: #o type: ''Oop''>
    <returns: ''Oop''>
    | sz n neg k s i p |
    sz := self oopSize: o.
    self lgEnsure: 8 * (sz + 1).
    n := self lgLoad: o buf: (Lisp at: ''lg-a'').
    neg := self isLgNeg: o.
    k := self lgDigits: n base: base.
    Lisp call: ''gc-ensure!'' with: 48 + k.
    s := Lisp call: ''oop-alloc'' with: (Lisp at: ''cls-string'') with: self fmtBytes with: k + (neg ifTrue: [1] ifFalse: [0]).
    i := 0.
    p := 0.
    neg ifTrue: [Memory u8At: s + 24 put: 45. p := 1].
    [i < k] whileTrue: [Memory u8At: ((s + 24) + p) + i put: (Memory u8At: (Lisp at: ''lg-r'') + ((k - i) - 1)). i := i + 1].
    ^s
  ]
  SysRtNumbers class >> lgRead: s base: base [
    <lisp: ''lg-read''>
    <arg: #s type: ''Oop''>
    <returns: ''Oop''>
    | len n |
    len := self oopSize: s.
    self lgEnsure: len.
    n := self lgParse: (s + 24 as: ''Word'') len: len base: base.
    n < 0 ifTrue: [^(Lisp at: ''st-nil'')].
    ^self lgResult: (Lisp at: ''lg-a'') n: n neg: (Lisp at: ''lg-pneg'')
  ]
  SysRtNumbers class >> isPtr: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(o bitAnd: 3) not
  ]
  SysRtNumbers class >> isInt: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^o bitAnd: 1
  ]
  SysRtNumbers class >> intVal: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^o >> 1
  ]
  SysRtNumbers class >> stInt: n [
    <inline>
    <returns: ''Oop''>
    ^((n << 1) bitOr: 1) as: ''Oop''
  ]
  SysRtNumbers class >> isFloat: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(o bitAnd: 7) = 2
  ]
  SysRtNumbers class >> floatImmBits: v [
    <arg: #v type: ''Oop''>
    | r rot |
    r := (v as: ''Word'') >>> 3.
    r <= 1 ifTrue: [^r << 63].
    rot := (((r >>> 53) + 896) << 53) bitOr: (r bitAnd: self floatLowMask).
    ^(rot >>> 1) bitOr: (rot << 63)
  ]
  SysRtNumbers class >> isFloatImmOk: w [
    <inline>
    | e |
    e := (w >>> 52) bitAnd: 2047.
    ^(w << 1) = 0 or: [e > 896 and: [e < 1152]]
  ]
  SysRtNumbers class >> floatImm: w [
    | rot |
    rot := (w << 1) bitOr: (w >>> 63).
    (w << 1) = 0 ifTrue: [^(rot << 3) bitOr: 2].
    ^(((((rot >>> 53) - 896) << 53) bitOr: (rot bitAnd: self floatLowMask)) << 3) bitOr: 2
  ]
  SysRtNumbers class >> floatCanon: w [
    <inline>
    ^(Float equal: w to: w) ifTrue: [w] ifFalse: [9221120237041090560]
  ]
  SysRtNumbers class >> oopSize: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(Memory at: o + 16) >> 8
  ]
  SysRtNumbers class >> oopFmt: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(Memory at: o + 16) bitAnd: 3
  ]
  SysRtNumbers class >> oopAt: o i: i [
    <inline>
    <arg: #o type: ''Oop''>
    <returns: ''Oop''>
    ^(Memory at: o + ((i + 3) * 8)) as: ''Oop''
  ]
  SysRtNumbers class >> isBytesObj: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(self isPtr: o) and: [(self oopFmt: o) = self fmtBytes]
  ]
  SysRtNumbers class >> max: a b: b [
    <inline>
    ^a > b ifTrue: [a] ifFalse: [b]
  ]
  SysRtNumbers class >> min: a b: b [
    <inline>
    ^a < b ifTrue: [a] ifFalse: [b]
  ]
  SysRtNumbers class >> arg: argc i: i [
    <inline>
    <returns: ''Oop''>
    ^self oopAt: (Lisp at: ''ip-ctx'') i: (self argSlot: argc i: i)
  ]
  SysRtNumbers class >> argSlot: argc i: i [
    <inline>
    ^(Lisp at: ''ip-sp'') - ((argc - i) + 1)
  ]
  SysRtNumbers class >> primReturn: argc v: v [
    <inline>
    <arg: #v type: ''Oop''>
    Lisp at: ''ip-sp'' put: (Lisp at: ''ip-sp'') - (argc + 1).
    self push: v.
    ^1
  ]
  SysRtNumbers class >> push: v [
    <arg: #v type: ''Oop''>
    self ctxAtPut: (Lisp at: ''ip-ctx'') i: (Lisp at: ''ip-sp'') v: v.
    Lisp at: ''ip-sp'' put: (Lisp at: ''ip-sp'') + 1
  ]
  SysRtNumbers class >> ctxAtPut: o i: i v: v [
    <inline>
    <barrier>
    <arg: #o type: ''Oop''>
    <arg: #v type: ''Oop''>
    ^Memory at: o + ((i + 3) * 8) put: v
  ]
  SysRtNumbers class >> stBool: b [
    <inline>
    <returns: ''Oop''>
    ^b ifTrue: [(Lisp at: ''st-true'')] ifFalse: [(Lisp at: ''st-false'')]
  ]
  SysRtNumbers class >> fmtBytes [ <constant> ^1 ]
  SysRtNumbers class >> floatLowMask [ <constant> ^9007199254740991 ]
  SysRtNumbers class >> lgPrim: n argc: argc [
    <lisp: ''lg-prim!''>
    | a b s neg aneg na nb r r2 r3 q r4 arr |
    a := self arg: argc i: 0.
    b := self arg: argc i: 1.
    s := n = 341 ifTrue: [(Lisp at: ''st-false'')] ifFalse: [self arg: argc i: 2].
    ((self isLgInt: a) and: [(self isLgInt: b) and: [s = (Lisp at: ''st-true'') or: [s = (Lisp at: ''st-false'')]]]) not ifTrue: [^0].
    neg := s = (Lisp at: ''st-true'').
    aneg := self isLgNeg: a.
    self lgEnsure: ((self lgSize: a) + (self lgSize: b)) + 8.
    na := self lgLoad: a buf: (Lisp at: ''lg-a'').
    nb := self lgLoad: b buf: (Lisp at: ''lg-b'').
    ((n = 337 or: [n = 339]) and: [(n = 337 ifTrue: [(self max: na b: nb) + 1] ifFalse: [na + nb]) > (Lisp at: ''lg-max'')]) ifTrue: [^0].
    (n = 339 and: [(self lgMulCost: na nb: nb) > (Lisp at: ''lg-mul-work'')]) ifTrue: [^0].
    n = 337 ifTrue: [r := self lgResult: (Lisp at: ''lg-r'') n: (self lgAdd: (Lisp at: ''lg-a'') na: na b: (Lisp at: ''lg-b'') nb: nb r: (Lisp at: ''lg-r'')) neg: neg. r ifTrue: [^self primReturn: argc v: r]. ^0].
    n = 338 ifTrue: [(self lgCmp: (Lisp at: ''lg-a'') na: na b: (Lisp at: ''lg-b'') nb: nb) < 0 ifTrue: [^0]. r2 := self lgResult: (Lisp at: ''lg-r'') n: (self lgSub: (Lisp at: ''lg-a'') na: na b: (Lisp at: ''lg-b'') nb: nb r: (Lisp at: ''lg-r'')) neg: neg. r2 ifTrue: [^self primReturn: argc v: r2]. ^0].
    n = 339 ifTrue: [r3 := self lgResult: (Lisp at: ''lg-r'') n: (self lgMul: (Lisp at: ''lg-a'') na: na b: (Lisp at: ''lg-b'') nb: nb r: (Lisp at: ''lg-r'')) neg: neg. r3 ifTrue: [^self primReturn: argc v: r3]. ^0].
    n = 340 ifTrue: [(nb = 0 or: [self isLgDivTooLong: na nb: nb]) ifTrue: [^0]. self lgDivmod: (Lisp at: ''lg-a'') na: na b: (Lisp at: ''lg-b'') nb: nb. Lisp call: ''gc-ensure!'' with: ((self lgRoom: (Lisp at: ''lg-qn'')) + (self lgRoom: (Lisp at: ''lg-rn''))) + 64. q := self lgMake: (Lisp at: ''lg-q'') n: (Lisp at: ''lg-qn'') neg: neg. r4 := self lgMake: (Lisp at: ''lg-r'') n: (Lisp at: ''lg-rn'') neg: aneg. (q and: [r4]) ifTrue: [arr := Lisp call: ''array-new'' with: 2. self oopAtPut: arr i: 0 v: q. self oopAtPut: arr i: 1 v: r4. ^self primReturn: argc v: arr]. ^0].
    ^self primReturn: argc v: (self stInt: (self lgCmp: (Lisp at: ''lg-a'') na: na b: (Lisp at: ''lg-b'') nb: nb))
  ]
  SysRtNumbers class >> oopAtPut: o i: i v: v [
    <inline>
    <barrier>
    <arg: #o type: ''Oop''>
    <arg: #v type: ''Oop''>
    | p |
    p := o + (24 + (8 * i)).
    Memory at: p put: v.
    ^Lisp call: ''wb-at!'' with: o with: p with: v
  ]

]' ]
  "47-unicode.lisp : UTF-8, classes et largeurs des points de code"
  SysRuntime class >> unicodeSource [ ^'SysModule subclass: SysRtUnicode [
  SysRtUnicode class >> u8Decode: s i: i [
    <lisp: ''u8-decode''>
    <arg: #s type: ''Oop''>
    ^self u8DecodeRaw: (s + 24 as: ''Word'') n: (self oopSize: s) i: i
  ]
  SysRtUnicode class >> u8DecodeRaw: p n: n i: i [
    <lisp: ''u8-decode-raw''>
    | b k c j ok d |
    b := Memory u8At: p + i.
    k := b < 128 ifTrue: [0] ifFalse: [b < 194 ifTrue: [-1] ifFalse: [b < 224 ifTrue: [1] ifFalse: [b < 240 ifTrue: [2] ifFalse: [b < 245 ifTrue: [3] ifFalse: [-1]]]]].
    Lisp at: ''u8-next'' put: i + 1.
    k <= 0 ifTrue: [^b].
    (i + k) >= n ifTrue: [^b].
    c := b bitAnd: (k = 1 ifTrue: [31] ifFalse: [k = 2 ifTrue: [15] ifFalse: [7]]).
    j := 1.
    ok := 1.
    [ok and: [j <= k]] whileTrue: [d := Memory u8At: (p + i) + j. (d >= 128 and: [d < 192]) ifTrue: [c := (c << 6) bitOr: (d bitAnd: 63)] ifFalse: [ok := 0]. j := j + 1].
    (ok and: [(k = 2 and: [c < 2048]) or: [(k = 3 and: [c < 65536]) or: [(c >= 55296 and: [c < 57344]) or: [c > 1114111]]]]) ifTrue: [ok := 0].
    ok ifTrue: [Lisp at: ''u8-next'' put: (i + k) + 1. ^c].
    ^b
  ]
  SysRtUnicode class >> u8Size: c [
    <lisp: ''u8-size''>
    c < 128 ifTrue: [^1].
    c < 2048 ifTrue: [^2].
    c < 65536 ifTrue: [^3].
    ^4
  ]
  SysRtUnicode class >> u8Store: p c: c [
    <lisp: ''u8-store!''>
    c < 128 ifTrue: [^Memory u8At: p put: c].
    c < 2048 ifTrue: [Memory u8At: p put: (192 bitOr: (c >> 6)). ^Memory u8At: p + 1 put: (128 bitOr: (c bitAnd: 63))].
    c < 65536 ifTrue: [Memory u8At: p put: (224 bitOr: (c >> 12)). Memory u8At: p + 1 put: (128 bitOr: ((c >> 6) bitAnd: 63)). ^Memory u8At: p + 2 put: (128 bitOr: (c bitAnd: 63))].
    Memory u8At: p put: (240 bitOr: (c >> 18)).
    Memory u8At: p + 1 put: (128 bitOr: ((c >> 12) bitAnd: 63)).
    Memory u8At: p + 2 put: (128 bitOr: ((c >> 6) bitAnd: 63)).
    ^Memory u8At: p + 3 put: (128 bitOr: (c bitAnd: 63))
  ]
  SysRtUnicode class >> isCpValid: c [
    <lisp: ''cp-valid?''>
    ^c >= 0 and: [(c <= 1114111) and: [c < 55296 or: [c >= 57344]]]
  ]
  SysRtUnicode class >> isCpEvenPairs: c [
    <lisp: ''cp-even-pairs?''>
    ^(c >= 256 and: [c <= 303]) or: [(c >= 306 and: [c <= 311]) or: [c >= 330 and: [c <= 375]]]
  ]
  SysRtUnicode class >> isCpOddPairs: c [
    <lisp: ''cp-odd-pairs?''>
    ^(c >= 313 and: [c <= 328]) or: [c >= 377 and: [c <= 382]]
  ]
  SysRtUnicode class >> cpLower: c [
    <lisp: ''cp-lower''>
    c < 65 ifTrue: [^c].
    c <= 90 ifTrue: [^c + 32].
    c < 192 ifTrue: [^c].
    c <= 222 ifTrue: [c = 215 ifTrue: [^c]. ^c + 32].
    c < 256 ifTrue: [^c].
    c < 384 ifTrue: [c = 376 ifTrue: [^255]. (self isCpEvenPairs: c) ifTrue: [(c bitAnd: 1) = 0 ifTrue: [^c + 1]. ^c]. (self isCpOddPairs: c) ifTrue: [(c bitAnd: 1) = 1 ifTrue: [^c + 1]. ^c]. ^c].
    c < 902 ifTrue: [^c].
    c = 902 ifTrue: [^940].
    (c >= 904 and: [c <= 906]) ifTrue: [^c + 37].
    c = 908 ifTrue: [^972].
    (c >= 910 and: [c <= 911]) ifTrue: [^c + 63].
    (c >= 913 and: [c <= 937]) ifTrue: [c = 930 ifTrue: [^c]. ^c + 32].
    c < 1024 ifTrue: [^c].
    c < 1040 ifTrue: [^c + 80].
    c < 1072 ifTrue: [^c + 32].
    ^c
  ]
  SysRtUnicode class >> cpUpper: c [
    <lisp: ''cp-upper''>
    c < 97 ifTrue: [^c].
    c <= 122 ifTrue: [^c - 32].
    c < 224 ifTrue: [^c].
    c <= 254 ifTrue: [c = 247 ifTrue: [^c]. ^c - 32].
    c = 255 ifTrue: [^376].
    c < 256 ifTrue: [^c].
    c < 384 ifTrue: [(self isCpEvenPairs: c) ifTrue: [(c bitAnd: 1) = 1 ifTrue: [^c - 1]. ^c]. (self isCpOddPairs: c) ifTrue: [(c bitAnd: 1) = 0 ifTrue: [^c - 1]. ^c]. ^c].
    c < 940 ifTrue: [^c].
    c = 940 ifTrue: [^902].
    (c >= 941 and: [c <= 943]) ifTrue: [^c - 37].
    c = 962 ifTrue: [^931].
    (c >= 945 and: [c <= 969]) ifTrue: [^c - 32].
    c = 972 ifTrue: [^908].
    (c >= 973 and: [c <= 974]) ifTrue: [^c - 63].
    c < 1072 ifTrue: [^c].
    c < 1104 ifTrue: [^c - 32].
    c < 1120 ifTrue: [^c - 80].
    ^c
  ]
  SysRtUnicode class >> isCpLowerOnly: c [
    <lisp: ''cp-lower-only?''>
    ^c = 223 or: [(c = 312) or: [(c = 329) or: [(c = 305) or: [(c = 383) or: [(c = 170) or: [(c = 186) or: [c = 181]]]]]]]
  ]
  SysRtUnicode class >> isCpIsUpper: c [
    <lisp: ''cp-is-upper?''>
    ^(self cpLower: c) ~= c
  ]
  SysRtUnicode class >> isCpIsLower: c [
    <lisp: ''cp-is-lower?''>
    ^(self cpUpper: c) ~= c or: [self isCpLowerOnly: c]
  ]
  SysRtUnicode class >> isCpLetter: c [
    <lisp: ''cp-letter?''>
    c < 128 ifTrue: [^(c >= 65 and: [c <= 90]) or: [c >= 97 and: [c <= 122]]].
    c < 256 ifTrue: [^c = 170 or: [(c = 181) or: [(c = 186) or: [c >= 192 and: [(c ~= 215) and: [c ~= 247]]]]]].
    c < 688 ifTrue: [^1].
    c < 902 ifTrue: [^0].
    c < 1024 ifTrue: [^c ~= 903 and: [c ~= 1014]].
    c < 1154 ifTrue: [^1].
    c < 1162 ifTrue: [^0].
    c < 1328 ifTrue: [^1].
    c < 1329 ifTrue: [^0].
    c <= 1366 ifTrue: [^1].
    (c >= 1377 and: [c <= 1415]) ifTrue: [^1].
    (c >= 1488 and: [c <= 1514]) ifTrue: [^1].
    (c >= 1568 and: [c <= 1610]) ifTrue: [^1].
    (c >= 7680 and: [c <= 8188]) ifTrue: [^1].
    (c >= 12353 and: [c <= 12438]) ifTrue: [^1].
    (c >= 12449 and: [c <= 12538]) ifTrue: [^1].
    (c >= 13312 and: [c <= 19903]) ifTrue: [^1].
    (c >= 19968 and: [c <= 40959]) ifTrue: [^1].
    (c >= 44032 and: [c <= 55203]) ifTrue: [^1].
    (c >= 63744 and: [c <= 64255]) ifTrue: [^1].
    ^0
  ]
  SysRtUnicode class >> u8Count: s [
    <lisp: ''u8-count''>
    <arg: #s type: ''Oop''>
    | i n k |
    i := 0.
    n := self oopSize: s.
    k := 0.
    [i < n] whileTrue: [(self oopByteAt: s i: i) < 128 ifTrue: [i := i + 1] ifFalse: [self u8Decode: s i: i. i := (Lisp at: ''u8-next'')]. k := k + 1].
    ^k
  ]
  SysRtUnicode class >> isU8Valid: s [
    <lisp: ''u8-valid?''>
    <arg: #s type: ''Oop''>
    | i n ok |
    i := 0.
    n := self oopSize: s.
    ok := 1.
    [ok and: [i < n]] whileTrue: [(self oopByteAt: s i: i) < 128 ifTrue: [i := i + 1] ifFalse: [self u8Decode: s i: i. (Lisp at: ''u8-next'') = (i + 1) ifTrue: [ok := 0]. i := (Lisp at: ''u8-next'')]].
    ^ok
  ]
  SysRtUnicode class >> isU8Ascii: s [
    <lisp: ''u8-ascii?''>
    <arg: #s type: ''Oop''>
    | i n ok |
    i := 0.
    n := self oopSize: s.
    ok := 1.
    [ok and: [i < n]] whileTrue: [(self oopByteAt: s i: i) >= 128 ifTrue: [ok := 0]. i := i + 1].
    ^ok
  ]
  SysRtUnicode class >> u8ByteIndex: s k: k [
    <lisp: ''u8-byte-index''>
    <arg: #s type: ''Oop''>
    | i n j |
    i := 0.
    n := self oopSize: s.
    j := 0.
    [i < n and: [j < k]] whileTrue: [(self oopByteAt: s i: i) < 128 ifTrue: [i := i + 1] ifFalse: [self u8Decode: s i: i. i := (Lisp at: ''u8-next'')]. j := j + 1].
    ^i
  ]
  SysRtUnicode class >> u8CaseInto: s d: d k: k [
    <lisp: ''u8-case-into!''>
    <arg: #s type: ''Oop''>
    <arg: #d type: ''Oop''>
    | i n b c e |
    i := 0.
    n := self oopSize: s.
    [i < n] whileTrue: [b := self oopByteAt: s i: i. b < 128 ifTrue: [self oopByteAtPut: d i: i v: (k = 1 ifTrue: [self cpUpper: b] ifFalse: [self cpLower: b]). i := i + 1] ifFalse: [c := self u8Decode: s i: i. e := (Lisp at: ''u8-next''). e = (i + 1) ifTrue: [self oopByteAtPut: d i: i v: b] ifFalse: [self u8Store: (d + 24 as: ''Word'') + i c: (k = 1 ifTrue: [self cpUpper: c] ifFalse: [self cpLower: c])]. i := e]]
  ]
  SysRtUnicode class >> u8ReverseInto: s d: d [
    <lisp: ''u8-reverse-into!''>
    <arg: #s type: ''Oop''>
    <arg: #d type: ''Oop''>
    | i n e |
    i := 0.
    n := self oopSize: s.
    [i < n] whileTrue: [self u8Decode: s i: i. e := (Lisp at: ''u8-next''). Memory copyTo: (d + 24 as: ''Word'') + (n - e) from: (s + 24 as: ''Word'') + i count: e - i. i := e]
  ]
  SysRtUnicode class >> ciFindU: a b: b [
    <lisp: ''ci-find-u''>
    <arg: #a type: ''Oop''>
    <arg: #b type: ''Oop''>
    | n m i found p q ok x pn y qn |
    n := self oopSize: a.
    m := self oopSize: b.
    i := 0.
    found := 0.
    [found = 0 and: [(i + m) <= n]] whileTrue: [p := i. q := 0. ok := 1. [ok and: [q < m]] whileTrue: [p >= n ifTrue: [ok := 0] ifFalse: [x := self u8Decode: a i: p. pn := (Lisp at: ''u8-next''). y := self u8Decode: b i: q. qn := (Lisp at: ''u8-next''). (self cpLower: x) = (self cpLower: y) ifTrue: [p := pn. q := qn] ifFalse: [ok := 0]]]. ok ifTrue: [found := i + 1]. self u8Decode: a i: i. i := (Lisp at: ''u8-next'')].
    ^found
  ]
  SysRtUnicode class >> isCpIn: c lo: lo hi: hi [
    <lisp: ''cp-in?''>
    ^c >= lo and: [c <= hi]
  ]
  SysRtUnicode class >> cpWidth: c [
    <lisp: ''cp-width''>
    c < 768 ifTrue: [^1].
    c < 4352 ifTrue: [((self isCpIn: c lo: 768 hi: 879) or: [(self isCpIn: c lo: 1155 hi: 1161) or: [(self isCpIn: c lo: 1425 hi: 1469) or: [(c = 1471) or: [(self isCpIn: c lo: 1473 hi: 1474) or: [(self isCpIn: c lo: 1476 hi: 1477) or: [(c = 1479) or: [(self isCpIn: c lo: 1552 hi: 1562) or: [(self isCpIn: c lo: 1611 hi: 1631) or: [(c = 1648) or: [(self isCpIn: c lo: 1750 hi: 1756) or: [(self isCpIn: c lo: 1759 hi: 1764) or: [(self isCpIn: c lo: 1767 hi: 1768) or: [(self isCpIn: c lo: 1770 hi: 1773) or: [(c = 3633) or: [(self isCpIn: c lo: 3636 hi: 3642) or: [self isCpIn: c lo: 3655 hi: 3662]]]]]]]]]]]]]]]]) ifTrue: [^0]. ^1].
    c < 4448 ifTrue: [^2].
    c < 4608 ifTrue: [^0].
    c < 8203 ifTrue: [((self isCpIn: c lo: 6832 hi: 6911) or: [self isCpIn: c lo: 7616 hi: 7679]) ifTrue: [^0]. ^1].
    c < 8208 ifTrue: [^0].
    c < 8986 ifTrue: [((self isCpIn: c lo: 8234 hi: 8238) or: [(self isCpIn: c lo: 8288 hi: 8292) or: [self isCpIn: c lo: 8400 hi: 8447]]) ifTrue: [^0]. ^1].
    c < 11904 ifTrue: [((self isCpIn: c lo: 8986 hi: 8987) or: [(self isCpIn: c lo: 9001 hi: 9002) or: [(self isCpIn: c lo: 9193 hi: 9196) or: [(c = 9200) or: [(c = 9203) or: [(self isCpIn: c lo: 9725 hi: 9726) or: [(self isCpIn: c lo: 9748 hi: 9749) or: [(self isCpIn: c lo: 9800 hi: 9811) or: [(c = 9855) or: [(c = 9875) or: [(c = 9889) or: [(self isCpIn: c lo: 9898 hi: 9899) or: [(self isCpIn: c lo: 9917 hi: 9918) or: [(self isCpIn: c lo: 9924 hi: 9925) or: [(c = 9934) or: [(c = 9940) or: [(c = 9962) or: [(self isCpIn: c lo: 9970 hi: 9971) or: [(c = 9973) or: [(c = 9978) or: [(c = 9981) or: [(c = 9989) or: [(self isCpIn: c lo: 9994 hi: 9995) or: [(c = 10024) or: [(c = 10060) or: [(c = 10062) or: [(self isCpIn: c lo: 10067 hi: 10069) or: [(c = 10071) or: [(self isCpIn: c lo: 10133 hi: 10135) or: [(c = 10160) or: [(c = 10175) or: [(self isCpIn: c lo: 11035 hi: 11036) or: [(c = 11088) or: [c = 11093]]]]]]]]]]]]]]]]]]]]]]]]]]]]]]]]]) ifTrue: [^2]. ^1].
    c < 12351 ifTrue: [^2].
    c = 12351 ifTrue: [^1].
    c < 42192 ifTrue: [^2].
    c < 44032 ifTrue: [(self isCpIn: c lo: 43360 hi: 43391) ifTrue: [^2]. ^1].
    c < 55204 ifTrue: [^2].
    c < 63744 ifTrue: [^1].
    c < 64256 ifTrue: [^2].
    c < 65024 ifTrue: [^1].
    c < 65040 ifTrue: [^0].
    c < 65050 ifTrue: [^2].
    c < 65056 ifTrue: [^1].
    c < 65072 ifTrue: [^0].
    c < 65136 ifTrue: [^2].
    c = 65279 ifTrue: [^0].
    c < 65281 ifTrue: [^1].
    c < 65377 ifTrue: [^2].
    c < 65504 ifTrue: [^1].
    c < 65511 ifTrue: [^2].
    c < 94176 ifTrue: [^1].
    c < 101632 ifTrue: [((self isCpIn: c lo: 94176 hi: 94180) or: [c >= 94208]) ifTrue: [^2]. ^1].
    c < 110592 ifTrue: [^1].
    c < 111360 ifTrue: [^2].
    c < 126980 ifTrue: [^1].
    c < 131072 ifTrue: [(c = 126980 or: [(c = 127183) or: [(c = 127374) or: [(self isCpIn: c lo: 127377 hi: 127386) or: [(self isCpIn: c lo: 127488 hi: 127490) or: [(self isCpIn: c lo: 127504 hi: 127547) or: [(self isCpIn: c lo: 127552 hi: 127560) or: [(self isCpIn: c lo: 127568 hi: 127569) or: [(self isCpIn: c lo: 127584 hi: 127589) or: [(self isCpIn: c lo: 127744 hi: 128591) or: [(self isCpIn: c lo: 128640 hi: 128767) or: [(self isCpIn: c lo: 128992 hi: 129003) or: [(self isCpIn: c lo: 129280 hi: 129535) or: [self isCpIn: c lo: 129648 hi: 129791]]]]]]]]]]]]]) ifTrue: [^2]. ^1].
    c < 262142 ifTrue: [^2].
    c < 917504 ifTrue: [^1].
    c < 917632 ifTrue: [^0].
    c < 917760 ifTrue: [^1].
    c < 918000 ifTrue: [^0].
    ^1
  ]
  SysRtUnicode class >> u8WidthUpto: s n: n [
    <lisp: ''u8-width-upto''>
    <arg: #s type: ''Oop''>
    | i lim w b |
    i := 0.
    lim := self min: n b: (self oopSize: s).
    w := 0.
    [i < lim] whileTrue: [b := self oopByteAt: s i: i. b < 128 ifTrue: [w := w + 1. i := i + 1] ifFalse: [w := w + (self cpWidth: (self u8Decode: s i: i)). i := (Lisp at: ''u8-next'')]].
    ^w
  ]
  SysRtUnicode class >> u8ByteAtColumn: s col: col [
    <lisp: ''u8-byte-at-column''>
    <arg: #s type: ''Oop''>
    | i n c stop b cp e w |
    i := 0.
    n := self oopSize: s.
    c := 0.
    stop := 0.
    [stop not and: [i < n]] whileTrue: [b := self oopByteAt: s i: i. cp := b < 128 ifTrue: [b] ifFalse: [self u8Decode: s i: i]. e := b < 128 ifTrue: [i + 1] ifFalse: [(Lisp at: ''u8-next'')]. w := b < 128 ifTrue: [1] ifFalse: [self cpWidth: cp]. w = 0 ifTrue: [i := e] ifFalse: [c >= col ifTrue: [stop := 1] ifFalse: [(c + w) > col ifTrue: [stop := 1] ifFalse: [c := c + w. i := e]]]].
    ^i
  ]
  SysRtUnicode class >> u8PrevStart: s i: i [
    <lisp: ''u8-prev-start''>
    <arg: #s type: ''Oop''>
    | j k back b |
    j := i - 1.
    j < 0 ifTrue: [^0].
    k := j.
    back := 0.
    [k > 0 and: [(back < 3) and: [b := self oopByteAt: s i: k. b >= 128 and: [b < 192]]]] whileTrue: [k := k - 1. back := back + 1].
    self u8Decode: s i: k.
    (Lisp at: ''u8-next'') = i ifTrue: [j := k].
    ^j
  ]
  SysRtUnicode class >> u8PrevChar: s i: i [
    <lisp: ''u8-prev-char''>
    <arg: #s type: ''Oop''>
    | p |
    p := self u8PrevStart: s i: i.
    [p > 0 and: [(self cpWidth: (self u8Decode: s i: p)) = 0]] whileTrue: [p := self u8PrevStart: s i: p].
    ^p
  ]
  SysRtUnicode class >> u8NextChar: s i: i [
    <lisp: ''u8-next-char''>
    <arg: #s type: ''Oop''>
    | n p go |
    n := self oopSize: s.
    i >= n ifTrue: [^n].
    self u8Decode: s i: i.
    p := (Lisp at: ''u8-next'').
    go := 1.
    [go and: [p < n]] whileTrue: [(self cpWidth: (self u8Decode: s i: p)) = 0 ifTrue: [p := (Lisp at: ''u8-next'')] ifFalse: [go := 0]].
    ^p
  ]
  SysRtUnicode class >> oopSize: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(Memory at: o + 16) >> 8
  ]
  SysRtUnicode class >> oopByteAt: o i: i [
    <inline>
    <arg: #o type: ''Oop''>
    ^Memory u8At: (o + 24) + i
  ]
  SysRtUnicode class >> oopByteAtPut: o i: i v: v [
    <inline>
    <arg: #o type: ''Oop''>
    ^Memory u8At: (o + 24) + i put: v
  ]
  SysRtUnicode class >> min: a b: b [
    <inline>
    ^a < b ifTrue: [a] ifFalse: [b]
  ]
]' ]
  "47-dbcodec.lisp : primitives du codec de la base objet (db-encode! ajoutée à l'étape 10b, #310)"
  SysRuntime class >> dbcodecSource [ ^'SysModule subclass: SysRtDbCodec [
  SysRtDbCodec class >> dbByte [
    <lisp: ''db-byte!''>
    | b |
    (Lisp at: ''db-pos'') >= (Lisp at: ''db-lim'') ifTrue: [Lisp at: ''db-bad'' put: 1. ^0].
    b := Memory u8At: (Lisp at: ''db-base'') + (Lisp at: ''db-pos'').
    Lisp at: ''db-pos'' put: (Lisp at: ''db-pos'') + 1.
    ^b
  ]
  SysRtDbCodec class >> dbVarint [
    <lisp: ''db-varint!''>
    | v shift more b |
    v := 0.
    shift := 0.
    more := 1.
    [more and: [(Lisp at: ''db-bad'') not]] whileTrue: [b := self dbByte. (shift >= 56 and: [shift > 56 or: [b > 63]]) ifTrue: [Lisp at: ''db-bad'' put: 1] ifFalse: [v := v bitOr: ((b bitAnd: 127) << shift). shift := shift + 7. more := b >= 128]].
    ^v
  ]
  SysRtDbCodec class >> dbValue: marker [
    <lisp: ''db-value!''>
    | t c |
    t := self dbByte.
    Lisp at: ''db-kind'' put: 0.
    (Lisp at: ''db-bad'') ifTrue: [0] ifFalse: [t >= 16 ifTrue: [Lisp at: ''db-val'' put: (self stInt: t - 16)] ifFalse: [t = 7 ifTrue: [Lisp at: ''db-kind'' put: 1. Lisp at: ''db-oid'' put: (self dbVarint)] ifFalse: [t = 0 ifTrue: [Lisp at: ''db-val'' put: (Lisp at: ''st-nil'')] ifFalse: [t = 1 ifTrue: [Lisp at: ''db-val'' put: (Lisp at: ''st-true'')] ifFalse: [t = 2 ifTrue: [Lisp at: ''db-val'' put: (Lisp at: ''st-false'')] ifFalse: [t = 3 ifTrue: [Lisp at: ''db-val'' put: (self stInt: (self dbVarint))] ifFalse: [t = 4 ifTrue: [Lisp at: ''db-val'' put: (self stInt: -1 - (self dbVarint))] ifFalse: [t = 5 ifTrue: [c := self dbVarint. c > 1114111 ifTrue: [Lisp at: ''db-bad'' put: 1] ifFalse: [Lisp at: ''db-val'' put: (Lisp call: ''st-char'' with: c)]] ifFalse: [t = 6 ifTrue: [Lisp at: ''db-val'' put: (self dbSymbol)] ifFalse: [t = 10 ifTrue: [Lisp at: ''db-val'' put: marker] ifFalse: [Lisp at: ''db-bad'' put: 1]]]]]]]]]]]
  ]
  SysRtDbCodec class >> dbSymbol [
    <lisp: ''db-symbol!''>
    <returns: ''Oop''>
    | n |
    n := self dbVarint.
    ((Lisp at: ''db-bad'') or: [((Lisp at: ''db-pos'') + n) > (Lisp at: ''db-lim'')]) ifTrue: [Lisp at: ''db-bad'' put: 1. ^(Lisp at: ''st-nil'')].
    (Lisp at: ''db-sym'') = 0 ifTrue: [Lisp at: ''db-sym'' put: (SysRtBase sbNew)].
    SysRtBase sbReset: (Lisp at: ''db-sym'').
    SysRtBase sbPutn: (Lisp at: ''db-sym'') p: (Lisp at: ''db-base'') + (Lisp at: ''db-pos'') k: n.
    Lisp at: ''db-pos'' put: (Lisp at: ''db-pos'') + n.
    ^Lisp call: ''st-symbol'' with: (SysRtBase sbStr: (Lisp at: ''db-sym''))
  ]
  SysRtDbCodec class >> dbNoteRef: slot oid: oid [
    <lisp: ''db-note-ref!''>
    | cap n |
    ((Lisp at: ''db-nrefs'') + 2) >= (Lisp at: ''db-refs-cap'') ifTrue: [cap := (Lisp at: ''db-refs-cap'') = 0 ifTrue: [64] ifFalse: [2 * (Lisp at: ''db-refs-cap'')]. n := SysRtBase xmalloc: 8 * cap. (Lisp at: ''db-refs'') ifTrue: [SysRtBase memcpy: n src: (Lisp at: ''db-refs'') n: 8 * (Lisp at: ''db-nrefs'')]. Lisp at: ''db-refs'' put: n. Lisp at: ''db-refs-cap'' put: cap].
    Memory at: (Lisp at: ''db-refs'') + ((Lisp at: ''db-nrefs'') * 8) put: slot.
    Memory at: (Lisp at: ''db-refs'') + (((Lisp at: ''db-nrefs'') + 1) * 8) put: oid.
    Lisp at: ''db-nrefs'' put: (Lisp at: ''db-nrefs'') + 2
  ]
  SysRtDbCodec class >> dbRefsArray [
    <lisp: ''db-refs-array''>
    <returns: ''Oop''>
    | a i |
    a := Lisp call: ''oop-alloc'' with: (Lisp at: ''cls-array'') with: self fmtPtr with: (Lisp at: ''db-nrefs'').
    i := 0.
    [i < (Lisp at: ''db-nrefs'')] whileTrue: [Lisp call: ''oop-at-put!'' with: a with: i with: (self stInt: (Memory at: (Lisp at: ''db-refs'') + (i * 8))). i := i + 1].
    ^a
  ]
  SysRtDbCodec class >> dbIndexedSize: o [
    <lisp: ''db-indexed-size''>
    <arg: #o type: ''Oop''>
    ^(self oopSize: o) - (Lisp call: ''fixed-of'' with: o)
  ]
  SysRtDbCodec class >> dbFill: obj slots: slots k: k fmt: fmt marker: marker [
    <lisp: ''db-fill!''>
    <arg: #slots type: ''Oop''>
    | i n fixed slot j j2 t |
    Lisp at: ''db-nrefs'' put: 0.
    i := 0.
    n := self oopSize: slots.
    fixed := Lisp call: ''fixed-of'' with: obj.
    [i < n and: [(Lisp at: ''db-bad'') not]] whileTrue: [self dbValue: marker. (Lisp at: ''db-bad'') not ifTrue: [slot := self intVal: (self oopAt: slots i: i). (Lisp at: ''db-kind'') = 1 ifTrue: [slot > 0 ifTrue: [self dbNoteRef: slot oid: (Lisp at: ''db-oid'')]] ifFalse: [slot > 0 ifTrue: [Lisp call: ''oop-at-put!'' with: obj with: slot - 1 with: (Lisp at: ''db-val'')]]]. i := i + 1].
    ((Lisp at: ''db-bad'') not and: [k > 0]) ifTrue: [fmt = self fmtPtr ifTrue: [j := 0. [j < k and: [(Lisp at: ''db-bad'') not]] whileTrue: [self dbValue: marker. (Lisp at: ''db-bad'') not ifTrue: [(Lisp at: ''db-kind'') = 1 ifTrue: [self dbNoteRef: 0 - (j + 1) oid: (Lisp at: ''db-oid'')] ifFalse: [Lisp call: ''oop-at-put!'' with: obj with: fixed + j with: (Lisp at: ''db-val'')]]. j := j + 1]] ifFalse: [fmt = self fmtBytes ifTrue: [((Lisp at: ''db-pos'') + k) > (Lisp at: ''db-lim'') ifTrue: [Lisp at: ''db-bad'' put: 1] ifFalse: [Memory copyTo: obj + 24 from: (Lisp at: ''db-base'') + (Lisp at: ''db-pos'') count: k. Lisp at: ''db-pos'' put: (Lisp at: ''db-pos'') + k]] ifFalse: [j2 := 0. [j2 < k and: [(Lisp at: ''db-bad'') not]] whileTrue: [t := self dbByte. t = 3 ifTrue: [Lisp call: ''oop-at-put!'' with: obj with: fixed + j2 with: (self dbVarint)] ifFalse: [t = 4 ifTrue: [Lisp call: ''oop-at-put!'' with: obj with: fixed + j2 with: -1 - (self dbVarint)] ifFalse: [Lisp at: ''db-bad'' put: 1]]. j2 := j2 + 1]]]].
    ^(Lisp at: ''db-bad'') not and: [(Lisp at: ''db-pos'') = (Lisp at: ''db-lim'')]
  ]
  SysRtDbCodec class >> dbScanRefs: n k: k fmt: fmt [
    <lisp: ''db-scan-refs!''>
    | i total t m j t2 |
    Lisp at: ''db-nrefs'' put: 0.
    i := 0.
    total := n + (fmt = self fmtPtr ifTrue: [k] ifFalse: [0]).
    [i < total and: [(Lisp at: ''db-bad'') not]] whileTrue: [t := self dbByte. (Lisp at: ''db-bad'') ifTrue: [0] ifFalse: [t >= 16 ifTrue: [0] ifFalse: [t = 7 ifTrue: [self dbNoteRef: 0 oid: (self dbVarint)] ifFalse: [(t = 0 or: [(t = 1) or: [(t = 2) or: [t = 10]]]) ifTrue: [0] ifFalse: [(t = 3 or: [(t = 4) or: [t = 5]]) ifTrue: [self dbVarint] ifFalse: [(t = 6 or: [(t = 8) or: [t = 9]]) ifTrue: [m := self dbVarint. ((Lisp at: ''db-pos'') + m) > (Lisp at: ''db-lim'') ifTrue: [Lisp at: ''db-bad'' put: 1] ifFalse: [Lisp at: ''db-pos'' put: (Lisp at: ''db-pos'') + m]] ifFalse: [Lisp at: ''db-bad'' put: 1]]]]]]. i := i + 1].
    ((Lisp at: ''db-bad'') not and: [k > 0]) ifTrue: [fmt = self fmtBytes ifTrue: [((Lisp at: ''db-pos'') + k) > (Lisp at: ''db-lim'') ifTrue: [Lisp at: ''db-bad'' put: 1] ifFalse: [Lisp at: ''db-pos'' put: (Lisp at: ''db-pos'') + k]] ifFalse: [fmt = self fmtWords ifTrue: [j := 0. [j < k and: [(Lisp at: ''db-bad'') not]] whileTrue: [t2 := self dbByte. (t2 = 3 or: [t2 = 4]) ifTrue: [self dbVarint] ifFalse: [Lisp at: ''db-bad'' put: 1]. j := j + 1]]]].
    ^(Lisp at: ''db-bad'') not and: [(Lisp at: ''db-pos'') = (Lisp at: ''db-lim'')]
  ]
  SysRtDbCodec class >> dbOutByte: b [
    <lisp: ''db-out-byte!''>
    ^SysRtBase sbPutc: (Lisp at: ''db-out'') c: b
  ]
  SysRtDbCodec class >> dbOutVarint: v [
    <lisp: ''db-out-varint!''>
    | v2 |
    v2 := v.
    [v2 >= 128] whileTrue: [self dbOutByte: (v2 bitAnd: 127) + 128. v2 := v2 >> 7].
    ^self dbOutByte: v2
  ]
  SysRtDbCodec class >> dbOutBytes: o [
    <lisp: ''db-out-bytes!''>
    <arg: #o type: ''Oop''>
    self dbOutVarint: (self oopSize: o).
    ^SysRtBase sbPutn: (Lisp at: ''db-out'') p: o + 24 k: (self oopSize: o)
  ]
  SysRtDbCodec class >> isDbImmediate: v marker: marker [
    <lisp: ''db-immediate?''>
    <arg: #v type: ''Oop''>
    ^(self isInt: v) or: [(Lisp call: ''float-value?'' with: v) or: [(Lisp call: ''large?'' with: v) or: [(v = (Lisp at: ''st-nil'')) or: [(v = (Lisp at: ''st-true'')) or: [(v = (Lisp at: ''st-false'')) or: [(v = marker) or: [((self oopClass: v) = (Lisp at: ''cls-character'')) or: [((self oopClass: v) = (Lisp at: ''cls-symbol'')) or: [Lisp call: ''class-obj?'' with: v]]]]]]]]]
  ]
  SysRtDbCodec class >> isDbPlainValue: v [
    <lisp: ''db-plain-value?''>
    <arg: #v type: ''Oop''>
    | c a |
    (self isPtr: v) not ifTrue: [^1].
    (self oopClass: v) = (Lisp at: ''cls-symbol'') ifTrue: [^Lisp call: ''global-symbol?'' with: v].
    (Lisp call: ''class-obj?'' with: v) ifTrue: [c := (self oopClass: v) = (Lisp at: ''cls-metaclass'') ifTrue: [self oopAt: v i: self clsThis] ifFalse: [v]. a := Lisp call: ''global-find'' with: (Lisp call: ''oop-cstr'' with: (Lisp call: ''class-name'' with: c)). ^a and: [(self oopAt: a i: 1) = c]].
    ^1
  ]
  SysRtDbCodec class >> dbOutValue: v marker: marker [
    <lisp: ''db-out-value!''>
    <arg: #v type: ''Oop''>
    | n k |
    (self isInt: v) ifTrue: [n := self intVal: v. n < 0 ifTrue: [self dbOutByte: 4. ^self dbOutVarint: -1 - n]. n < 240 ifTrue: [^self dbOutByte: n + 16]. self dbOutByte: 3. ^self dbOutVarint: n].
    (Lisp call: ''float-value?'' with: v) ifTrue: [k := Lisp call: ''fl-text!'' with: (Lisp call: ''float-bits'' with: v). self dbOutByte: 11. self dbOutVarint: k. ^SysRtBase sbPutn: (Lisp at: ''db-out'') p: (Lisp at: ''fl-buf'') + 8 k: k].
    (Lisp call: ''large?'' with: v) ifTrue: [self dbOutByte: ((Lisp call: ''lg-neg?'' with: v) ifTrue: [13] ifFalse: [12]). ^self dbOutBytes: v].
    v = (Lisp at: ''st-nil'') ifTrue: [^self dbOutByte: 0].
    v = (Lisp at: ''st-true'') ifTrue: [^self dbOutByte: 1].
    v = (Lisp at: ''st-false'') ifTrue: [^self dbOutByte: 2].
    v = marker ifTrue: [^self dbOutByte: 10].
    (self oopClass: v) = (Lisp at: ''cls-character'') ifTrue: [self dbOutByte: 5. ^self dbOutVarint: (self intVal: (self oopAt: v i: 0))].
    (self oopClass: v) = (Lisp at: ''cls-symbol'') ifTrue: [self dbOutByte: 6. ^self dbOutBytes: v].
    (self oopClass: v) = (Lisp at: ''cls-metaclass'') ifTrue: [self dbOutByte: 9. ^self dbOutBytes: (Lisp call: ''class-name'' with: (self oopAt: v i: self clsThis))].
    self dbOutByte: 8.
    ^self dbOutBytes: (Lisp call: ''class-name'' with: v)
  ]
  SysRtDbCodec class >> dbField: obj slots: slots i: i [
    <lisp: ''db-field''>
    <returns: ''Oop''>
    <arg: #slots type: ''Oop''>
    <arg: #obj type: ''Oop''>
    | slot |
    slot := self intVal: (self oopAt: slots i: i).
    slot = 0 ifTrue: [^(Lisp at: ''st-nil'')].
    ^self oopAt: obj i: slot - 1
  ]
  SysRtDbCodec class >> dbCountRefs: obj slots: slots fmt: fmt marker: marker [
    <lisp: ''db-count-refs''>
    <arg: #slots type: ''Oop''>
    <arg: #obj type: ''Oop''>
    | c i n j k fixed |
    c := 0.
    i := 0.
    n := self oopSize: slots.
    [i < n] whileTrue: [(self isDbImmediate: (self dbField: obj slots: slots i: i) marker: marker) not ifTrue: [c := c + 1]. i := i + 1].
    fmt = self fmtPtr ifTrue: [j := 0. k := self dbIndexedSize: obj. fixed := Lisp call: ''fixed-of'' with: obj. [j < k] whileTrue: [(self isDbImmediate: (self oopAt: obj i: fixed + j) marker: marker) not ifTrue: [c := c + 1]. j := j + 1]].
    ^c
  ]
  SysRtDbCodec class >> isPtr: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(o bitAnd: 3) not
  ]
  SysRtDbCodec class >> isInt: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^o bitAnd: 1
  ]
  SysRtDbCodec class >> intVal: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^o >> 1
  ]
  SysRtDbCodec class >> stInt: n [
    <inline>
    <returns: ''Oop''>
    ^((n << 1) bitOr: 1) as: ''Oop''
  ]
  SysRtDbCodec class >> isFloat: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(o bitAnd: 7) = 2
  ]
  SysRtDbCodec class >> oopSize: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(Memory at: o + 16) >> 8
  ]
  SysRtDbCodec class >> oopFmt: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(Memory at: o + 16) bitAnd: 3
  ]
  SysRtDbCodec class >> oopAt: o i: i [
    <inline>
    <arg: #o type: ''Oop''>
    <returns: ''Oop''>
    ^(Memory at: o + ((i + 3) * 8)) as: ''Oop''
  ]
  SysRtDbCodec class >> oopByteAt: o i: i [
    <inline>
    <arg: #o type: ''Oop''>
    ^Memory u8At: (o + 24) + i
  ]
  SysRtDbCodec class >> oopByteAtPut: o i: i v: v [
    <inline>
    <arg: #o type: ''Oop''>
    ^Memory u8At: (o + 24) + i put: v
  ]
  SysRtDbCodec class >> max: a b: b [
    <inline>
    ^a > b ifTrue: [a] ifFalse: [b]
  ]
  SysRtDbCodec class >> min: a b: b [
    <inline>
    ^a < b ifTrue: [a] ifFalse: [b]
  ]
  SysRtDbCodec class >> arg: argc i: i [
    <inline>
    <returns: ''Oop''>
    ^self oopAt: (Lisp at: ''ip-ctx'') i: (self argSlot: argc i: i)
  ]
  SysRtDbCodec class >> argSlot: argc i: i [
    <inline>
    ^(Lisp at: ''ip-sp'') - ((argc - i) + 1)
  ]
  SysRtDbCodec class >> primReturn: argc v: v [
    <inline>
    <arg: #v type: ''Oop''>
    Lisp at: ''ip-sp'' put: (Lisp at: ''ip-sp'') - (argc + 1).
    self push: v.
    ^1
  ]
  SysRtDbCodec class >> push: v [
    <arg: #v type: ''Oop''>
    self ctxAtPut: (Lisp at: ''ip-ctx'') i: (Lisp at: ''ip-sp'') v: v.
    Lisp at: ''ip-sp'' put: (Lisp at: ''ip-sp'') + 1
  ]
  SysRtDbCodec class >> ctxAtPut: o i: i v: v [
    <inline>
    <barrier>
    <arg: #o type: ''Oop''>
    <arg: #v type: ''Oop''>
    ^Memory at: o + ((i + 3) * 8) put: v
  ]
  SysRtDbCodec class >> stBool: b [
    <inline>
    <returns: ''Oop''>
    ^b ifTrue: [Lisp at: ''st-true''] ifFalse: [Lisp at: ''st-false'']
  ]
  SysRtDbCodec class >> oopClass: o [
    <inline>
    <arg: #o type: ''Oop''>
    <returns: ''Oop''>
    ^(o bitAnd: 3) = 0 ifTrue: [(Memory at: o) as: ''Oop''] ifFalse: [(o bitAnd: 1) = 1 ifTrue: [Lisp at: ''cls-smallint''] ifFalse: [Lisp at: ''cls-smallfloat'']]
  ]
  SysRtDbCodec class >> fmtBytes [ <constant> ^1 ]
  SysRtDbCodec class >> clsThis [ <constant> ^5 ]
  SysRtDbCodec class >> fmtWords [ <constant> ^2 ]
  SysRtDbCodec class >> fmtPtr [ <constant> ^0 ]
  SysRtDbCodec class >> dbEncode: obj id: id slots: slots fmt: fmt oids: oids marker: marker [
    <lisp: ''db-encode!''>
    <arg: #obj type: ''Oop''>
    <arg: #slots type: ''Oop''>
    <arg: #oids type: ''Oop''>
    <var: #v type: ''Oop''>
    <var: #o type: ''Oop''>
    <var: #v2 type: ''Oop''>
    <var: #o2 type: ''Oop''>
    | k r ok i n v o fixed j v2 o2 j2 w |
    (Lisp at: ''db-out'') = 0 ifTrue: [Lisp at: ''db-out'' put: (SysRtBase sbNew)].
    Memory at: (Lisp at: ''db-out'') + 8 put: 0.
    k := self dbIndexedSize: obj.
    r := 0.
    ok := 1.
    i := 0.
    n := self oopSize: slots.
    self dbOutVarint: id.
    self dbOutVarint: k.
    [ok and: [i < n]] whileTrue: [v := self dbField: obj slots: slots i: i. (self isDbImmediate: v marker: marker) ifTrue: [(self isDbPlainValue: v) ifTrue: [self dbOutValue: v marker: marker] ifFalse: [ok := 0]] ifFalse: [r >= (self oopSize: oids) ifTrue: [ok := 0] ifFalse: [o := self oopAt: oids i: r. (self isInt: o) ifTrue: [self dbOutByte: 7. self dbOutVarint: (self intVal: o)] ifFalse: [ok := 0]. r := r + 1]]. i := i + 1].
    (ok and: [k > 0]) ifTrue: [fixed := Lisp call: ''fixed-of'' with: obj. fmt = self fmtPtr ifTrue: [j := 0. [ok and: [j < k]] whileTrue: [v2 := self oopAt: obj i: fixed + j. (self isDbImmediate: v2 marker: marker) ifTrue: [(self isDbPlainValue: v2) ifTrue: [self dbOutValue: v2 marker: marker] ifFalse: [ok := 0]] ifFalse: [r >= (self oopSize: oids) ifTrue: [ok := 0] ifFalse: [o2 := self oopAt: oids i: r. (self isInt: o2) ifTrue: [self dbOutByte: 7. self dbOutVarint: (self intVal: o2)] ifFalse: [ok := 0]. r := r + 1]]. j := j + 1]] ifFalse: [fmt = self fmtBytes ifTrue: [SysRtBase sbPutn: (Lisp at: ''db-out'') p: obj + 24 k: k] ifFalse: [j2 := 0. [j2 < k] whileTrue: [w := (self oopAt: obj i: fixed + j2) as: ''Word''. w < 0 ifTrue: [self dbOutByte: 4. self dbOutVarint: -1 - w] ifFalse: [self dbOutByte: 3. self dbOutVarint: w]. j2 := j2 + 1]]]].
    ^ok and: [r = (self oopSize: oids)]
  ]

]' ]
  "21-primtable.lisp à 26-ports.lisp : table des primitives, vérification des méthodes, sûreté de la structure, symboles des vats, capacités, ports (rt-measure! ajoutée à l'étape 10b, #310 : l'adresse d'une fonction s'écrit #sélecteur)"
  SysRuntime class >> verifySource [ ^'SysModule subclass: SysRtVerify [
  SysRtVerify class >> primTableInit [
    <lisp: ''prim-table-init!''>
    | i |
    Lisp at: ''prim-names-tab'' put: (SysRtBase xmalloc: 8 * self primTableSize).
    Lisp at: ''prim-genres-tab'' put: (SysRtBase xmalloc: self primTableSize).
    i := 0.
    [i < self primTableSize] whileTrue: [Memory at: (Lisp at: ''prim-names-tab'') + (i * 8) put: 0. Memory u8At: (Lisp at: ''prim-genres-tab'') + i put: 0. i := i + 1].
    Lisp at: ''prim-by-name'' put: (SysRtBase hashNew: 1)
  ]
  SysRtVerify class >> primDef: n name: name genre: genre group: group [
    <lisp: ''prim-def!''>
    <returns: ''Oop''>
    Memory at: (Lisp at: ''prim-names-tab'') + (n * 8) put: name.
    Memory u8At: (Lisp at: ''prim-genres-tab'') + n put: genre.
    Memory u8At: (Lisp at: ''prim-group'') + n put: group.
    genre = 0 ifTrue: [Memory u8At: (Lisp at: ''prim-direct'') + n put: group].
    ^SysRtBase hashPut: (Lisp at: ''prim-by-name'') k: name v: n
  ]
  SysRtVerify class >> primNumberOf: name [
    <lisp: ''prim-number-of''>
    (SysRtBase hashHas: (Lisp at: ''prim-by-name'') k: name) ifTrue: [^SysRtBase hashGet: (Lisp at: ''prim-by-name'') k: name].
    ^0
  ]
  SysRtVerify class >> primNameOf: n [
    <lisp: ''prim-name-of''>
    (n > 0 and: [n < self primTableSize]) ifTrue: [^Memory at: (Lisp at: ''prim-names-tab'') + (n * 8)].
    ^0
  ]
  SysRtVerify class >> primGenreOf: n [
    <lisp: ''prim-genre-of''>
    (n > 0 and: [n < self primTableSize]) ifTrue: [^(Memory u8At: (Lisp at: ''prim-genres-tab'') + n) bitAnd: 127].
    ^0
  ]
  SysRtVerify class >> primFast: n [
    <lisp: ''prim-fast!''>
    ^Memory u8At: (Lisp at: ''prim-genres-tab'') + n put: ((Memory u8At: (Lisp at: ''prim-genres-tab'') + n) bitOr: 128)
  ]
  SysRtVerify class >> isPrimFast: n [
    <lisp: ''prim-fast?''>
    ^n > 0 and: [(n < self primTableSize) and: [((Memory u8At: (Lisp at: ''prim-genres-tab'') + n) bitAnd: 128) ~= 0]]
  ]
  SysRtVerify class >> isFrozen: o [
    <lisp: ''frozen?''>
    <arg: #o type: ''Oop''>
    ^(self isPtr: o) and: [(Memory at: o + 16) bitAnd: self metaFrozen]
  ]
  SysRtVerify class >> freeze: o [
    <lisp: ''freeze!''>
    <arg: #o type: ''Oop''>
    ((self isPtr: o) and: [o ~= (Lisp at: ''st-nil'')]) ifTrue: [^Memory at: o + 16 put: ((Memory at: o + 16) bitOr: self metaFrozen)].
    ^0
  ]
  SysRtVerify class >> frozenTable: o [
    <lisp: ''frozen-table''>
    <arg: #o type: ''Oop''>
    <returns: ''Oop''>
    self freeze: o.
    ^o
  ]
  SysRtVerify class >> isVfIn: x lo: lo hi: hi [
    <lisp: ''vf-in?''>
    ^x >= lo and: [x <= hi]
  ]
  SysRtVerify class >> vfFail: msg [
    <lisp: ''vf-fail!''>
    Lisp at: ''vf-msg'' put: msg
  ]
  SysRtVerify class >> vfEnsure: n [
    <lisp: ''vf-ensure!''>
    n > (Lisp at: ''vf-cap'') ifTrue: [Lisp at: ''vf-cap'' put: (self max: n b: 1024). Lisp at: ''vf-depth'' put: (SysRtBase xmalloc: 8 * (Lisp at: ''vf-cap'')). Lisp at: ''vf-start'' put: (SysRtBase xmalloc: (Lisp at: ''vf-cap'') + 16). ^0].
    ^0
  ]
  SysRtVerify class >> isVfSym: o [
    <lisp: ''vf-sym?''>
    <arg: #o type: ''Oop''>
    ^(self isPtr: o) and: [(self oopClass: o) = (Lisp at: ''cls-symbol'')]
  ]
  SysRtVerify class >> isVfInt: o [
    <lisp: ''vf-int?''>
    <arg: #o type: ''Oop''>
    ^self isInt: o
  ]
  SysRtVerify class >> isVfInherits: c a: a [
    <lisp: ''vf-inherits?''>
    <var: #c2 type: ''Oop''>
    <arg: #c type: ''Oop''>
    <arg: #a type: ''Oop''>
    | c2 k r |
    c2 := c.
    k := 0.
    r := 0.
    [r not and: [(k < 10000) and: [(self isPtr: c2) and: [c2 ~= (Lisp at: ''st-nil'')]]]] whileTrue: [c2 = a ifTrue: [r := 1]. c2 := self oopAt: c2 i: self clsSuper. k := k + 1].
    ^r
  ]
  SysRtVerify class >> isVfAssoc: o [
    <lisp: ''vf-assoc?''>
    <arg: #o type: ''Oop''>
    ^(self isPtr: o) and: [(Lisp call: ''class-obj?'' with: (self oopClass: o)) and: [self isVfInherits: (self oopClass: o) a: (Lisp at: ''cls-assoc'')]]
  ]
  SysRtVerify class >> vfFixed: c [
    <lisp: ''vf-fixed''>
    <arg: #c type: ''Oop''>
    ((Lisp call: ''class-obj?'' with: c) and: [(self isVfInt: (self oopAt: c i: self clsFixed)) and: [(Lisp call: ''class-fixed'' with: c) >= 0]]) ifTrue: [^Lisp call: ''class-fixed'' with: c].
    ^-1
  ]
  SysRtVerify class >> processClass [
    <lisp: ''process-class''>
    <returns: ''Oop''>
    (Lisp at: ''cls-process'') = 0 ifTrue: [Lisp at: ''cls-process'' put: (Lisp call: ''find-class'' with: ''Process'')].
    ^(Lisp at: ''cls-process'')
  ]
  "genre des champs en lecture seule des instances de c : 1 métaclasse, 2 méthode, 3 contexte, 4 bloc,
   5 caractère, 6 processus, 7 miroir, capacité, cellule de port, table de symboles d''un vat, 8 vat, 0
   aucun ; une classe héritée de plusieurs : le plus petit genre. Un seul parcours de la chaîne des
   superclasses (épique #413, étape 7 : neuf parcours coûtaient près de 900 instructions par écriture
   d''un champ d''un autre objet dans une version optimisée)"
  SysRtVerify class >> vfRoKind: c [
    <lisp: ''vf-ro-kind''>
    <arg: #c type: ''Oop''>
    <var: #c2 type: ''Oop''>
    | c2 k r g pr sm ca pc vs va |
    (self oopClass: c) = (Lisp at: ''cls-metaclass'') ifTrue: [^1].
    "classes du runtime lues une fois (0 : absente du noyau), puis comparées à chaque maillon"
    pr := self processClass. sm := self smirrorClass. ca := self capaClass. pc := self pcellClass.
    vs := self vatsymsClass. va := self vatClass.
    c2 := c.
    k := 0.
    r := 0.
    [(k < 10000) and: [(self isPtr: c2) and: [c2 ~= (Lisp at: ''st-nil'')]]] whileTrue: [
      g := 0.
      c2 = (Lisp at: ''cls-method'') ifTrue: [g := 2] ifFalse: [
      c2 = (Lisp at: ''cls-context'') ifTrue: [g := 3] ifFalse: [
      c2 = (Lisp at: ''cls-block'') ifTrue: [g := 4] ifFalse: [
      c2 = (Lisp at: ''cls-character'') ifTrue: [g := 5] ifFalse: [
      c2 = pr ifTrue: [g := 6] ifFalse: [
      (c2 = sm or: [c2 = ca or: [c2 = pc or: [c2 = vs]]]) ifTrue: [g := 7] ifFalse: [
      c2 = va ifTrue: [g := 8]]]]]]].
      (g ~= 0 and: [r = 0 or: [g < r]]) ifTrue: [r := g].
      c2 := self oopAt: c2 i: self clsSuper.
      k := k + 1].
    ^r
  ]
  SysRtVerify class >> isVfRo: kind i: i [
    <lisp: ''vf-ro?''>
    kind = 0 ifTrue: [^0].
    kind = 1 ifTrue: [^i < self clsSlots].
    kind = 2 ifTrue: [^i < self mSize].
    kind = 3 ifTrue: [^i < self cFixed].
    kind = 4 ifTrue: [^i < 3].
    kind = 5 ifTrue: [^i < 1].
    kind = 7 ifTrue: [^1].
    kind = 8 ifTrue: [^i = 0 or: [i = self vatGcwork]].
    ^(i < 8 and: [i ~= 3]) or: [i >= 11]
  ]
  SysRtVerify class >> isRuntimeField: o i: i v: v [
    <lisp: ''runtime-field?''>
    <arg: #o type: ''Oop''>
    | k |
    (self isImm: o) ifTrue: [^0].
    (Lisp call: ''class-obj?'' with: o) ifTrue: [^i < self clsSlots and: [(i = self clsSuper and: [v = (Lisp at: ''st-nil'')]) not]].
    k := self vfRoKind: (self oopClass: o).
    ^k ~= 2 and: [self isVfRo: k i: i]
  ]
  SysRtVerify class >> isRuntimeMadeClass: c [
    <lisp: ''runtime-made-class?''>
    <arg: #c type: ''Oop''>
    ^(self isPtr: c) and: [(self oopClass: c) = (Lisp at: ''cls-metaclass'') or: [(c = (Lisp at: ''cls-context'')) or: [(c = (Lisp at: ''cls-symbol'')) or: [(c = (self processClass)) or: [(c = (Lisp at: ''cls-smirror'')) or: [(c = (self vatsymsClass)) or: [(c = (Lisp at: ''cls-capa'')) or: [((Lisp at: ''cls-pcell'') ~= 0 and: [c = (Lisp at: ''cls-pcell'')]) or: [(Lisp at: ''cls-proxy'') ~= 0 and: [c = (Lisp at: ''cls-proxy'')]]]]]]]]]]
  ]
  SysRtVerify class >> isRuntimeMade: o [
    <lisp: ''runtime-made?''>
    <arg: #o type: ''Oop''>
    ^(self isPtr: o) and: [(Lisp call: ''class-obj?'' with: o) or: [self isRuntimeMadeClass: (self oopClass: o)]]
  ]
  SysRtVerify class >> isShapeFixed: c [
    <lisp: ''shape-fixed?''>
    <arg: #c type: ''Oop''>
    ^(Lisp call: ''class-obj?'' with: c) and: [((self oopClass: c) ~= (Lisp at: ''cls-metaclass'')) and: [(self isVfInherits: (Lisp at: ''cls-undefined'') a: c) or: [(self isVfInherits: (Lisp at: ''cls-true'') a: c) or: [(self isVfInherits: (Lisp at: ''cls-false'') a: c) or: [(self isVfInherits: (Lisp at: ''cls-smallint'') a: c) or: [(self isVfInherits: (Lisp at: ''cls-float'') a: c) or: [(self isVfInherits: (Lisp at: ''cls-lpi'') a: c) or: [(self isVfInherits: (Lisp at: ''cls-array'') a: c) or: [(self isVfInherits: (Lisp at: ''cls-string'') a: c) or: [(self isVfInherits: (Lisp at: ''cls-symbol'') a: c) or: [(self isVfInherits: (Lisp at: ''cls-bytearray'') a: c) or: [(self isVfInherits: (Lisp at: ''cls-method'') a: c) or: [(self isVfInherits: (Lisp at: ''cls-context'') a: c) or: [(self isVfInherits: (Lisp at: ''cls-block'') a: c) or: [(self isVfInherits: (Lisp at: ''cls-assoc'') a: c) or: [(self isVfInherits: (Lisp at: ''cls-character'') a: c) or: [(self isVfInherits: (Lisp at: ''cls-class'') a: c) or: [(self isVfInherits: (Lisp at: ''cls-metaclass'') a: c) or: [(Lisp call: ''class-fixed'' with: c) > 0 and: [c = (self processClass) or: [(c = (Lisp call: ''find-class'' with: ''Semaphore'')) or: [(c = (Lisp call: ''find-class'' with: ''Message'')) or: [(c = (Lisp call: ''find-class'' with: ''Screen'')) or: [(c = (Lisp call: ''find-class'' with: ''Rect'')) or: [(c = (self smirrorClass)) or: [(c = (self vatsymsClass)) or: [(c = (self vatClass)) or: [(c = (self capaClass)) or: [(c = (self pcellClass)) or: [c = (Lisp call: ''proxy-class'')]]]]]]]]]]]]]]]]]]]]]]]]]]]]]]
  ]
  SysRtVerify class >> isVfArrayOrNil: o [
    <lisp: ''vf-array-or-nil?''>
    <arg: #o type: ''Oop''>
    ^o = (Lisp at: ''st-nil'') or: [(self isPtr: o) and: [(self oopClass: o) = (Lisp at: ''cls-array'')]]
  ]
  SysRtVerify class >> methodVerify: m cls: cls block: block [
    <lisp: ''method-verify!''>
    <arg: #m type: ''Oop''>
    <arg: #cls type: ''Oop''>
    ((self isInt: m) or: [((self oopClass: m) ~= (Lisp at: ''cls-method'')) or: [((self oopFmt: m) ~= self fmtPtr) or: [(self oopSize: m) < self mSize]]]) ifTrue: [^self vfFail: ''not a CompiledMethod''].
    (Lisp call: ''class-obj?'' with: cls) not ifTrue: [^self vfFail: ''no class''].
    ((self isVfInt: (self oopAt: m i: self mNargs)) and: [(self isVfInt: (self oopAt: m i: self mNtemps)) and: [(self isVfInt: (self oopAt: m i: self mStack)) and: [self isVfInt: (self oopAt: m i: self mPrim)]]]) not ifTrue: [^self vfFail: ''numArgs, numTemps, stackSize and primitive must be integers''].
    ((self isVfIn: (self methNargs: m) lo: 0 hi: 255) and: [(self isVfIn: (self methNtemps: m) lo: 0 hi: 255) and: [self isVfIn: (self methStack: m) lo: 0 hi: 1000]]) not ifTrue: [^self vfFail: ''numArgs, numTemps or stackSize out of range''].
    (Lisp call: ''bytes-obj?'' with: (self methCode: m)) not ifTrue: [^self vfFail: ''bytecodes must be a byte object''].
    (self isVfIn: (self oopSize: (self methCode: m)) lo: 1 hi: 65535) not ifTrue: [^self vfFail: ''bad bytecode size''].
    (self isVfArrayOrNil: (self methLits: m)) not ifTrue: [^self vfFail: ''literals must be an Array''].
    ((self methSel: m) = (Lisp at: ''st-nil'') or: [self isVfSym: (self methSel: m)]) not ifTrue: [^self vfFail: ''selector must be a Symbol''].
    ((self methOwner: m) = (Lisp at: ''st-nil'') or: [Lisp call: ''class-obj?'' with: (self methOwner: m)]) not ifTrue: [^self vfFail: ''methodClass must be a class''].
    (self isVfArrayOrNil: (self oopAt: m i: self mLines)) not ifTrue: [^self vfFail: ''lines must be an Array''].
    (self isVfArrayOrNil: (self oopAt: m i: self mNames)) not ifTrue: [^self vfFail: ''tempNames must be an Array''].
    (self vfFixed: cls) < 0 ifTrue: [^self vfFail: ''bad class''].
    (self isVfQuickOk: m cls: cls) not ifTrue: [^0].
    (self isVfPrimOk: m) not ifTrue: [^0].
    (self isVfCodeOk: m cls: cls block: block) not ifTrue: [^0].
    (self isVfBlocksOk: m cls: cls) not ifTrue: [^0].
    (self isFrozen: m) not ifTrue: [Lisp call: ''oop-at-put!'' with: m with: self mJit with: (Lisp at: ''st-nil'')].
    self freeze: m.
    self freeze: (self methCode: m).
    self freeze: (self methLits: m).
    self freeze: (self oopAt: m i: self mLines).
    self freeze: (self oopAt: m i: self mNames).
    ^1
  ]
  SysRtVerify class >> isVfPrimOk: m [
    <lisp: ''vf-prim-ok?''>
    <arg: #m type: ''Oop''>
    | p |
    p := self methPrim: m.
    p <= 0 ifTrue: [^1].
    (self primNameOf: p) = 0 ifTrue: [^self vfFail: ''undeclared primitive''].
    ((self primGenreOf: p) ~= 0 and: [(Lisp at: ''install-authority'') = 0]) ifTrue: [^self vfFail: ''authority primitive needs the root structure mirror''].
    ^1
  ]
  SysRtVerify class >> isVfQuickOk: m cls: cls [
    <lisp: ''vf-quick-ok?''>
    <arg: #m type: ''Oop''>
    <arg: #cls type: ''Oop''>
    | p fixed k |
    p := self methPrim: m.
    fixed := self vfFixed: cls.
    p >= -1 ifTrue: [^1].
    p <= -1000000 ifTrue: [k := -1000000 - p. k < 3 ifTrue: [^1]. (k - 3) < (self vfNlits: m) ifTrue: [^1]. ^self vfFail: ''quick constant: literal index out of range''].
    p > -1000 ifTrue: [(-2 - p) < fixed ifTrue: [^1]. ^self vfFail: ''quick getter: instance variable out of range''].
    (self methNargs: m) ~= 1 ifTrue: [^self vfFail: ''quick setter needs one argument''].
    (-1000 - p) >= fixed ifTrue: [^self vfFail: ''quick setter: instance variable out of range''].
    (self isVfRo: (self vfRoKind: cls) i: -1000 - p) ifTrue: [^self vfFail: ''assignment to a runtime field (read-only)''].
    ^1
  ]
  SysRtVerify class >> vfLit: m k: k [
    <lisp: ''vf-lit''>
    <returns: ''Oop''>
    <arg: #m type: ''Oop''>
    ^self oopAt: (self methLits: m) i: k
  ]
  SysRtVerify class >> vfNlits: m [
    <lisp: ''vf-nlits''>
    <arg: #m type: ''Oop''>
    (self methLits: m) = (Lisp at: ''st-nil'') ifTrue: [^0].
    ^self oopSize: (self methLits: m)
  ]
  SysRtVerify class >> isVfCodeOk: m cls: cls block: block [
    <lisp: ''vf-code-ok?''>
    <arg: #m type: ''Oop''>
    <arg: #cls type: ''Oop''>
    | code len ok pc nlits nslots fixed rokind op op2 x y t |
    code := self methCode: m.
    len := self oopSize: (self methCode: m).
    ok := 1.
    pc := 0.
    nlits := self vfNlits: m.
    nslots := (self methNargs: m) + (self methNtemps: m).
    fixed := self vfFixed: cls.
    rokind := self vfRoKind: cls.
    self vfEnsure: len + 1.
    Memory fill: (Lisp at: ''vf-start'') words: ((len + 8) quo: 8) with: 0.
    [ok and: [pc < len]] whileTrue: [op := self oopByteAt: code i: pc. (op >= self opCount or: [(op = self opIrqReturn) or: [op = self opDiscardReturn]]) ifTrue: [ok := self vfFail: ''invalid opcode''] ifFalse: [(op >= self opFirstOptimized and: [(Lisp at: ''vf-allow-optimized'') not]) ifTrue: [ok := self vfFail: ''optimized-method opcode outside an optimized method''] ifFalse: [(pc + (Lisp call: ''op-length'' with: op)) > len ifTrue: [ok := self vfFail: ''truncated instruction''] ifFalse: [Memory u8At: (Lisp at: ''vf-start'') + pc put: 1. pc := pc + (Lisp call: ''op-length'' with: op)]]]].
    pc := 0.
    [ok and: [pc < len]] whileTrue: [op2 := self oopByteAt: code i: pc. x := (Lisp call: ''op-length'' with: op2) > 1 ifTrue: [self oopByteAt: code i: pc + 1] ifFalse: [0]. y := (Lisp call: ''op-length'' with: op2) > 2 ifTrue: [self oopByteAt: code i: pc + 2] ifFalse: [0]. (op2 = self opPushLit or: [op2 = self opPushBlock]) ifTrue: [x >= nlits ifTrue: [ok := self vfFail: ''literal index out of range''] ifFalse: [(op2 = self opPushBlock and: [(self isInt: (self vfLit: m k: x)) or: [(self oopClass: (self vfLit: m k: x)) ~= (Lisp at: ''cls-method'')]]) ifTrue: [ok := self vfFail: ''PUSH_BLOCK literal must be a CompiledMethod'']]] ifFalse: [(op2 = self opPushGlobal or: [op2 = self opStoreGlobal]) ifTrue: [(x >= nlits or: [(self isVfAssoc: (self vfLit: m k: x)) not]) ifTrue: [ok := self vfFail: ''global literal must be an Association'']] ifFalse: [(op2 = self opPushTemp or: [(op2 = self opStoreTemp) or: [(op2 = self opPushIvarOf) or: [op2 = self opStoreIvarOf]]]) ifTrue: [x >= nslots ifTrue: [ok := self vfFail: ''temporary index out of range'']] ifFalse: [op2 = self opTestClass ifTrue: [(x >= nlits or: [(Lisp call: ''class-obj?'' with: (self vfLit: m k: x)) not]) ifTrue: [ok := self vfFail: ''TEST_CLASS literal must be a class'']] ifFalse: [op2 = self opPushIvar ifTrue: [x >= fixed ifTrue: [ok := self vfFail: ''instance variable index out of range'']] ifFalse: [op2 = self opStoreIvar ifTrue: [x >= fixed ifTrue: [ok := self vfFail: ''instance variable index out of range''] ifFalse: [(self isVfRo: rokind i: x) ifTrue: [ok := self vfFail: ''assignment to a runtime field (read-only)'']]] ifFalse: [(op2 = self opPushOuter or: [op2 = self opStoreOuter]) ifTrue: [x > (Lisp at: ''vf-chain-n'') ifTrue: [ok := self vfFail: ''outer context out of range''] ifFalse: [x = 0 ifTrue: [y >= nslots ifTrue: [ok := self vfFail: ''outer variable out of range'']] ifFalse: [y >= (Memory at: (Lisp at: ''vf-chain'') + ((x - 1) * 8)) ifTrue: [ok := self vfFail: ''outer variable out of range'']]]] ifFalse: [(op2 = self opSend or: [(op2 = self opSuperSend) or: [(op2 = self opSendArith) or: [(op2 = self opSendSpecial) or: [op2 = self opIntArith]]]]) ifTrue: [(x >= nlits or: [(self isVfSym: (self vfLit: m k: x)) not]) ifTrue: [ok := self vfFail: ''selector literal must be a Symbol''] ifFalse: [((op2 = self opSendArith or: [op2 = self opIntArith]) and: [y >= (Memory at: (Lisp at: ''arith-ops'') + 8)]) ifTrue: [ok := self vfFail: ''bad SEND_ARITH operation''] ifFalse: [(op2 = self opSuperSend and: [(Lisp call: ''class-obj?'' with: (self methOwner: m)) not]) ifTrue: [ok := self vfFail: ''super send without methodClass'']]]] ifFalse: [(op2 = self opJump or: [(op2 = self opJumpFalse) or: [op2 = self opJumpTrue]]) ifTrue: [t := x + (y << 8). (t >= len or: [(Memory u8At: (Lisp at: ''vf-start'') + t) not]) ifTrue: [ok := self vfFail: ''bad jump target'']] ifFalse: [(op2 = self opBlockReturn or: [op2 = self opReturnHome]) ifTrue: [block not ifTrue: [ok := self vfFail: ''block return outside a block''] ifFalse: [(op2 = self opReturnHome and: [(pc + 1) >= len or: [(self oopByteAt: code i: pc + 1) ~= self opBlockReturn]]) ifTrue: [ok := self vfFail: ''RETURN_HOME must be followed by BLOCK_RETURN'']]]]]]]]]]]]. pc := pc + (Lisp call: ''op-length'' with: op2)].
    ok ifTrue: [^self isVfDepthOk: m code: code len: len].
    ^0
  ]
  SysRtVerify class >> vfSetDepth: t d: d [
    <lisp: ''vf-set-depth!''>
    | old |
    old := Memory at: (Lisp at: ''vf-depth'') + (t * 8).
    old < 0 ifTrue: [Memory at: (Lisp at: ''vf-depth'') + (t * 8) put: d. ^2].
    old = d ifTrue: [^1].
    ^0
  ]
  SysRtVerify class >> isVfDepthOk: m code: code len: len [
    <lisp: ''vf-depth-ok?''>
    <arg: #code type: ''Oop''>
    <arg: #m type: ''Oop''>
    | ok again limit i pc d known op n y need t r |
    ok := 1.
    again := 1.
    limit := (self methStack: m) - 2.
    i := 0.
    [i < len] whileTrue: [Memory at: (Lisp at: ''vf-depth'') + (i * 8) put: -1. i := i + 1].
    Memory at: (Lisp at: ''vf-depth'') + (0 * 8) put: 0.
    [ok and: [again]] whileTrue: [again := 0. pc := 0. d := -1. [ok and: [pc < len]] whileTrue: [known := Memory at: (Lisp at: ''vf-depth'') + (pc * 8). known >= 0 ifTrue: [(d >= 0 and: [d ~= known]) ifTrue: [ok := self vfFail: ''inconsistent stack depth'']. d := known] ifFalse: [d >= 0 ifTrue: [Memory at: (Lisp at: ''vf-depth'') + (pc * 8) put: d]]. op := self oopByteAt: code i: pc. n := pc + (Lisp call: ''op-length'' with: op). (ok and: [d >= 0]) ifTrue: [y := (Lisp call: ''op-kind'' with: op) = self kPair ifTrue: [self oopByteAt: code i: pc + 2] ifFalse: [0]. need := (op = self opSend or: [(op = self opSuperSend) or: [op = self opSendSpecial]]) ifTrue: [y + 1] ifFalse: [(op = self opSendArith or: [op = self opIntArith]) ifTrue: [2] ifFalse: [(op = self opPop or: [(op = self opDup) or: [(op = self opReturnTop) or: [(op = self opBlockReturn) or: [(op = self opReturnHome) or: [(op = self opJumpFalse) or: [(op = self opJumpTrue) or: [(op = self opStoreTemp) or: [(op = self opStoreIvar) or: [(op = self opStoreGlobal) or: [(op = self opStoreOuter) or: [(op = self opTestClass) or: [op = self opStoreIvarOf]]]]]]]]]]]]) ifTrue: [1] ifFalse: [0]]]. d < need ifTrue: [ok := self vfFail: ''stack underflow'']. d := d + (Lisp call: ''op-delta'' with: op with: y). d > limit ifTrue: [ok := self vfFail: ''stack deeper than stackSize'']. ok ifTrue: [(op = self opJump or: [(op = self opJumpFalse) or: [op = self opJumpTrue]]) ifTrue: [t := (self oopByteAt: code i: pc + 1) + ((self oopByteAt: code i: pc + 2) << 8). r := self vfSetDepth: t d: d. r = 0 ifTrue: [ok := self vfFail: ''inconsistent stack depth''] ifFalse: [(r = 2 and: [t <= pc]) ifTrue: [again := 1]]. op = self opJump ifTrue: [d := -1]] ifFalse: [(op = self opReturnTop or: [(op = self opReturnSelf) or: [op = self opBlockReturn]]) ifTrue: [d := -1]]]]. pc := n]. (ok and: [d >= 0]) ifTrue: [ok := self vfFail: ''code falls off the end'']].
    ^ok
  ]
  SysRtVerify class >> isVfBlocksOk: m cls: cls [
    <lisp: ''vf-blocks-ok?''>
    <arg: #m type: ''Oop''>
    <arg: #cls type: ''Oop''>
    | code len pc ok op b |
    code := self methCode: m.
    len := self oopSize: (self methCode: m).
    pc := 0.
    ok := 1.
    [ok and: [pc < len]] whileTrue: [op := self oopByteAt: code i: pc. op = self opPushBlock ifTrue: [(Lisp at: ''vf-chain-n'') >= self vfChainMax ifTrue: [ok := self vfFail: ''blocks nested too deeply''] ifFalse: [b := self vfLit: m k: (self oopByteAt: code i: pc + 1). self vfChainPush: (self methNargs: m) + (self methNtemps: m). ok := self methodVerify: b cls: cls block: 1. self vfChainPop]]. pc := pc + (Lisp call: ''op-length'' with: op)].
    ^ok
  ]
  SysRtVerify class >> vfChainPush: n [
    <lisp: ''vf-chain-push!''>
    | i |
    i := (Lisp at: ''vf-chain-n'').
    [i > 0] whileTrue: [Memory at: (Lisp at: ''vf-chain'') + (i * 8) put: (Memory at: (Lisp at: ''vf-chain'') + ((i - 1) * 8)). i := i - 1].
    Memory at: (Lisp at: ''vf-chain'') + (0 * 8) put: n.
    Lisp at: ''vf-chain-n'' put: (Lisp at: ''vf-chain-n'') + 1
  ]
  SysRtVerify class >> vfChainPop [
    <lisp: ''vf-chain-pop!''>
    | i |
    i := 0.
    [i < ((Lisp at: ''vf-chain-n'') - 1)] whileTrue: [Memory at: (Lisp at: ''vf-chain'') + (i * 8) put: (Memory at: (Lisp at: ''vf-chain'') + ((i + 1) * 8)). i := i + 1].
    Lisp at: ''vf-chain-n'' put: (Lisp at: ''vf-chain-n'') - 1
  ]
  SysRtVerify class >> methodVerifyTop: m cls: cls [
    <lisp: ''method-verify-top!''>
    <arg: #m type: ''Oop''>
    <arg: #cls type: ''Oop''>
    Lisp at: ''vf-chain-n'' put: 0.
    ^self methodVerify: m cls: cls block: 0
  ]
  SysRtVerify class >> isSealedConflict: c sel: sel m: m [
    <lisp: ''sealed-conflict?''>
    <arg: #m type: ''Oop''>
    <arg: #c type: ''Oop''>
    | old |
    old := Lisp call: ''lookup'' with: c with: sel.
    ^(self isPtr: old) and: [((self oopClass: old) = (Lisp at: ''cls-method'')) and: [(self isPrimFast: (self methPrim: old)) and: [(self methPrim: m) ~= (self methPrim: old)]]]
  ]
  SysRtVerify class >> methodInstall: c sel: sel m: m [
    <lisp: ''method-install!''>
    <arg: #m type: ''Oop''>
    <arg: #c type: ''Oop''>
    (self isSealedConflict: c sel: sel m: m) ifTrue: [^self vfFail: ''sealed method (fast path): a redefinition must keep its primitive''].
    (self methodVerifyTop: m cls: c) ifTrue: [Lisp call: ''class-add-method!'' with: c with: sel with: m. Lisp call: ''opt-invalidate-selector!'' with: sel. ^1].
    ^0
  ]
  SysRtVerify class >> classNoteUsed: c [
    <lisp: ''class-note-used!''>
    ^Memory at: c + 16 put: ((Memory at: c + 16) bitOr: self metaUsed)
  ]
  SysRtVerify class >> isClassUsed: c [
    <lisp: ''class-used?''>
    ^(Memory at: c + 16) bitAnd: self metaUsed
  ]
  SysRtVerify class >> methIvarsNeeded: m [
    <lisp: ''meth-ivars-needed''>
    <var: #b type: ''Oop''>
    <arg: #m type: ''Oop''>
    | p r code pc len op b |
    p := self methPrim: m.
    r := 0.
    (p < -1 and: [p > -1000]) ifTrue: [r := -1 - p] ifFalse: [(p <= -1000 and: [p > -1000000]) ifTrue: [r := -999 - p]].
    code := self methCode: m.
    pc := 0.
    (self isPtr: code) ifTrue: [len := self oopSize: code. [pc < len] whileTrue: [op := self oopByteAt: code i: pc. (op = self opPushIvar or: [op = self opStoreIvar]) ifTrue: [r := self max: r b: 1 + (self oopByteAt: code i: pc + 1)] ifFalse: [op = self opPushBlock ifTrue: [b := self vfLit: m k: (self oopByteAt: code i: pc + 1). ((self isPtr: b) and: [(self oopClass: b) = (Lisp at: ''cls-method'')]) ifTrue: [r := self max: r b: (self methIvarsNeeded: b)]]]. pc := pc + (Lisp call: ''op-length'' with: op)]].
    ^r
  ]
  SysRtVerify class >> classSomeSubclass: c [
    <lisp: ''class-some-subclass''>
    <var: #o type: ''Oop''>
    <var: #r type: ''Oop''>
    <returns: ''Oop''>
    | o r |
    (Lisp at: ''gc-phase'') = 2 ifTrue: [Lisp call: ''gc-sweep-step!'' with: (Lisp at: ''sth-end'')].
    o := (Lisp call: ''heap-first'') as: ''Oop''.
    r := (0) as: ''Oop''.
    [o and: [r not]] whileTrue: [((Lisp call: ''class-obj?'' with: o) and: [((self oopClass: o) ~= (Lisp at: ''cls-metaclass'')) and: [(Lisp call: ''class-super'' with: o) = c]]) ifTrue: [r := o]. o := (Lisp call: ''heap-after'' with: o) as: ''Oop''].
    ^r
  ]
  SysRtVerify class >> reshapeNewFixed: specs c: c [
    <lisp: ''reshape-new-fixed''>
    <arg: #specs type: ''Oop''>
    <arg: #c type: ''Oop''>
    | k |
    k := Lisp call: ''reshape-index'' with: specs with: c.
    k < 0 ifTrue: [^Lisp call: ''class-fixed'' with: c].
    ^self oopSize: (self oopAt: (self oopAt: specs i: k) i: 1)
  ]
  SysRtVerify class >> isReshapeSafe: argc [
    <lisp: ''reshape-safe?''>
    (self isReshapeSafeScan: (self arg: argc i: 1)) ifTrue: [^1].
    Lisp call: ''gc-full!''.
    ^self isReshapeSafeScan: (self arg: argc i: 1)
  ]
  SysRtVerify class >> isReshapeSafeScan: specs [
    <lisp: ''reshape-safe-scan?''>
    <var: #o type: ''Oop''>
    <arg: #specs type: ''Oop''>
    | ok i sp s o m |
    (Lisp at: ''gc-phase'') = 2 ifTrue: [Lisp call: ''gc-sweep-step!'' with: (Lisp at: ''sth-end'')].
    ok := 1.
    i := 0.
    [ok and: [i < (self oopSize: specs)]] whileTrue: [sp := self oopAt: specs i: i. s := (self oopAt: sp i: 3) = (Lisp at: ''st-nil'') ifTrue: [Lisp call: ''class-super'' with: (self oopAt: sp i: 0)] ifFalse: [self oopAt: sp i: 3]. (s ~= (Lisp at: ''st-nil'') and: [(self oopSize: (self oopAt: sp i: 1)) < (self reshapeNewFixed: specs c: s)]) ifTrue: [ok := 0]. i := i + 1].
    o := (Lisp call: ''heap-first'') as: ''Oop''.
    [ok and: [o]] whileTrue: [((Lisp call: ''class-obj?'' with: o) and: [((self oopClass: o) ~= (Lisp at: ''cls-metaclass'')) and: [((Lisp call: ''reshape-index'' with: specs with: o) < 0) and: [(Lisp call: ''class-obj?'' with: (Lisp call: ''class-super'' with: o)) and: [((Lisp call: ''reshape-index'' with: specs with: (Lisp call: ''class-super'' with: o)) >= 0) and: [(Lisp call: ''class-fixed'' with: o) < (self reshapeNewFixed: specs c: (Lisp call: ''class-super'' with: o))]]]]]) ifTrue: [ok := 0] ifFalse: [((self oopClass: o) = (Lisp at: ''cls-context'') or: [(self oopClass: o) = (Lisp at: ''cls-block'')]) ifTrue: [m := self oopAt: o i: ((self oopClass: o) = (Lisp at: ''cls-context'') ifTrue: [self cMethod] ifFalse: [1]). ((self isPtr: m) and: [((self oopClass: m) = (Lisp at: ''cls-method'')) and: [(Lisp call: ''class-obj?'' with: (self methOwner: m)) and: [((Lisp call: ''reshape-index'' with: specs with: (self methOwner: m)) >= 0) and: [(self methIvarsNeeded: m) > (self reshapeNewFixed: specs c: (self methOwner: m))]]]]) ifTrue: [ok := 0]]]. o := (Lisp call: ''heap-after'' with: o) as: ''Oop''].
    ^ok
  ]
  SysRtVerify class >> reshapeDropStale: argc [
    <lisp: ''reshape-drop-stale!''>
    | i |
    i := 0.
    [i < (self oopSize: (self arg: argc i: 1))] whileTrue: [[self reshapeDropOne: argc i: i] whileTrue: []. i := i + 1]
  ]
  SysRtVerify class >> reshapeDropOne: argc i: i [
    <lisp: ''reshape-drop-one!''>
    | c d j sel m c2 |
    c := self oopAt: (self oopAt: (self arg: argc i: 1) i: i) i: 0.
    d := self oopAt: c i: self clsMethods.
    j := 0.
    d ~= (Lisp at: ''st-nil'') ifTrue: [[j < (self oopSize: d)] whileTrue: [sel := self oopAt: d i: j. m := self oopAt: d i: j + 1. (sel ~= (Lisp at: ''st-nil'') and: [(self isPtr: m) and: [((self oopClass: m) = (Lisp at: ''cls-method'')) and: [(self methIvarsNeeded: m) > (Lisp call: ''class-fixed'' with: c)]]]) ifTrue: [Lisp call: ''gc-ensure!'' with: 64 + (8 * (self oopSize: d)). c2 := self oopAt: (self oopAt: (self arg: argc i: 1) i: i) i: 0. Lisp call: ''class-remove-method!'' with: c2 with: (self oopAt: (self oopAt: c2 i: self clsMethods) i: j). ^1]. j := j + 2]]
  ]
  SysRtVerify class >> smirrorClass [
    <lisp: ''smirror-class''>
    <returns: ''Oop''>
    (Lisp at: ''cls-smirror'') = 0 ifTrue: [Lisp at: ''cls-smirror'' put: (Lisp call: ''find-class'' with: ''StructureMirror'')].
    ^(Lisp at: ''cls-smirror'')
  ]
  SysRtVerify class >> isSmirror: o [
    <lisp: ''smirror?''>
    <arg: #o type: ''Oop''>
    ^(self isPtr: o) and: [((self smirrorClass) ~= 0) and: [(self oopClass: o) = (self smirrorClass)]]
  ]
  SysRtVerify class >> smirrorTarget: c [
    <lisp: ''smirror-target''>
    <returns: ''Oop''>
    <arg: #c type: ''Oop''>
    ((Lisp call: ''class-obj?'' with: c) and: [(self oopClass: c) = (Lisp at: ''cls-metaclass'')]) ifTrue: [^self oopAt: c i: self clsThis].
    ^c
  ]
  SysRtVerify class >> isSmirrorIn: a c: c [
    <lisp: ''smirror-in?''>
    <arg: #a type: ''Oop''>
    <arg: #c type: ''Oop''>
    | r i |
    r := 0.
    i := 0.
    [r not and: [i < (self oopSize: a)]] whileTrue: [((Lisp call: ''class-obj?'' with: (self oopAt: a i: i)) and: [self isVfInherits: c a: (self oopAt: a i: i)]) ifTrue: [r := 1]. i := i + 1].
    ^r
  ]
  SysRtVerify class >> isSmirrorAllows: m c: c [
    <lisp: ''smirror-allows?''>
    <var: #m2 type: ''Oop''>
    <arg: #m type: ''Oop''>
    <arg: #c type: ''Oop''>
    <var: #t type: ''Oop''>
    | m2 t ok done k |
    m2 := m.
    t := c = 0 ifTrue: [0 as: ''Oop''] ifFalse: [self smirrorTarget: c].
    ok := 1.
    done := 0.
    k := 0.
    [ok and: [done not]] whileTrue: [((self isSmirror: m2) not or: [k > 64]) ifTrue: [ok := 0] ifFalse: [m2 = (Lisp at: ''st-smirror'') ifTrue: [done := 1] ifFalse: [(self oopAt: m2 i: 2) = (Lisp at: ''st-true'') ifTrue: [ok := 0] ifFalse: [((self oopAt: m2 i: 1) ~= (Lisp at: ''st-nil'') and: [t = 0 or: [((Lisp call: ''class-obj?'' with: t) not) or: [(self isSmirrorIn: (self oopAt: m2 i: 1) c: t) not]]]) ifTrue: [ok := 0] ifFalse: [m2 := self oopAt: m2 i: 0. k := k + 1]]]]].
    ^ok
  ]
  SysRtVerify class >> isSmirrorOk: argc n: n c: c [
    <lisp: ''smirror-ok?''>
    <arg: #c type: ''Oop''>
    ^argc = n and: [self isSmirrorAllows: (self arg: argc i: argc) c: c]
  ]
  SysRtVerify class >> isSmirrorAllowsSpecs: m specs: specs [
    <lisp: ''smirror-allows-specs?''>
    <arg: #specs type: ''Oop''>
    <arg: #m type: ''Oop''>
    | ok i sp |
    ((self isPtr: specs) and: [(self oopClass: specs) = (Lisp at: ''cls-array'')]) not ifTrue: [^0].
    ok := 1.
    i := 0.
    [ok and: [i < (self oopSize: specs)]] whileTrue: [sp := self oopAt: specs i: i. ((self isInt: sp) or: [((self oopClass: sp) ~= (Lisp at: ''cls-array'')) or: [((self oopSize: sp) < 1) or: [(self isSmirrorAllows: m c: (self oopAt: sp i: 0)) not]]]) ifTrue: [ok := 0]. i := i + 1].
    ^ok
  ]
  SysRtVerify class >> smirrorNew: parent classes: classes [
    <lisp: ''smirror-new''>
    <returns: ''Oop''>
    <arg: #parent type: ''Oop''>
    <arg: #classes type: ''Oop''>
    | o |
    o := Lisp call: ''oop-alloc'' with: (self smirrorClass) with: self fmtPtr with: (Lisp call: ''class-fixed'' with: (self smirrorClass)).
    Lisp call: ''oop-at-put!'' with: o with: 0 with: parent.
    Lisp call: ''oop-at-put!'' with: o with: 1 with: classes.
    Lisp call: ''oop-at-put!'' with: o with: 2 with: (Lisp at: ''st-false'').
    ^o
  ]
  SysRtVerify class >> smirrorPrim: n argc: argc [
    <lisp: ''smirror-prim!''>
    | rcv a src copy i c i2 o v |
    rcv := self arg: argc i: 0.
    n = 303 ifTrue: [(rcv ~= (self smirrorClass) or: [(Lisp call: ''class-fixed'' with: rcv) < 3]) ifTrue: [^0]. (Lisp at: ''st-smirror-given'') ifTrue: [^self primReturn: argc v: (Lisp at: ''st-nil'')]. Lisp call: ''gc-ensure!'' with: 256. Lisp at: ''st-smirror'' put: (self smirrorNew: (Lisp at: ''st-nil'') classes: (Lisp at: ''st-nil'')). Lisp at: ''st-smirror-given'' put: 1. ^self primReturn: argc v: (Lisp at: ''st-smirror'')].
    n = 304 ifTrue: [a := self arg: argc i: 1. ((self isSmirror: rcv) and: [(self isSmirrorAllowsChain: rcv) and: [a = (Lisp at: ''st-nil'') or: [(self isPtr: a) and: [(self oopClass: a) = (Lisp at: ''cls-array'')]]]]) ifTrue: [Lisp call: ''gc-ensure!'' with: 256 + (8 * ((self arg: argc i: 1) = (Lisp at: ''st-nil'') ifTrue: [0] ifFalse: [self oopSize: (self arg: argc i: 1)])). src := self arg: argc i: 1. copy := src = (Lisp at: ''st-nil'') ifTrue: [(Lisp at: ''st-nil'')] ifFalse: [Lisp call: ''array-new'' with: (self oopSize: src)]. i := 0. copy ~= (Lisp at: ''st-nil'') ifTrue: [[i < (self oopSize: src)] whileTrue: [Lisp call: ''oop-at-put!'' with: copy with: i with: (self oopAt: src i: i). i := i + 1]]. ^self primReturn: argc v: (self smirrorNew: (self arg: argc i: 0) classes: copy)]. ^0].
    n = 305 ifTrue: [((self isSmirror: rcv) and: [rcv ~= (Lisp at: ''st-smirror'')]) ifTrue: [Lisp call: ''oop-at-put!'' with: rcv with: 2 with: (Lisp at: ''st-true''). ^self primReturn: argc v: rcv]. ^0].
    n = 306 ifTrue: [c := self arg: argc i: 1. ^self primReturn: argc v: (self stBool: ((self isSmirror: rcv) and: [c = (Lisp at: ''st-nil'') ifTrue: [self isSmirrorAllows: rcv c: (0 as: ''Oop'')] ifFalse: [(Lisp call: ''class-obj?'' with: c) and: [self isSmirrorAllows: rcv c: c]]]))].
    n = 307 ifTrue: [i2 := self arg: argc i: 1. o := self arg: argc i: 2. v := self arg: argc i: 3. (rcv = (Lisp at: ''st-smirror'') and: [((Lisp at: ''st-smirror'') ~= 0) and: [((Lisp at: ''vmw-child'')) and: [(argc = 3) and: [(self isInt: i2) and: [(self isPtr: o) and: [((self intVal: i2) >= 1) and: [((self intVal: i2) <= (self oopSize: o)) and: [((self oopFmt: o) ~= self fmtFree) and: [((self oopFmt: o) ~= self fmtBytes or: [(self isInt: v) and: [((self intVal: v) >= 0) and: [(self intVal: v) <= 255]]]) and: [(self oopFmt: o) ~= self fmtWords or: [self isInt: v]]]]]]]]]]]) ifTrue: [(self oopFmt: o) = self fmtBytes ifTrue: [self oopByteAtPut: o i: (self intVal: i2) - 1 v: (self intVal: v)] ifFalse: [(self oopFmt: o) = self fmtWords ifTrue: [Memory at: (o + 24) + (8 * ((self intVal: i2) - 1)) put: (self intVal: v)] ifFalse: [Lisp call: ''oop-at-put!'' with: o with: (self intVal: i2) - 1 with: v]]. Lisp at: ''smirror-unsafe-count'' put: (Lisp at: ''smirror-unsafe-count'') + 1. ^self primReturn: argc v: (self stInt: (Lisp call: ''heap-verify''))]. ^0].
    n = 308 ifTrue: [^self primReturn: argc v: (self stInt: (Lisp at: ''smirror-unsafe-count''))].
    ^(Lisp at: ''prim-unknown'')
  ]
  SysRtVerify class >> isSmirrorAllowsChain: m [
    <lisp: ''smirror-allows-chain?''>
    <var: #m2 type: ''Oop''>
    <arg: #m type: ''Oop''>
    | m2 ok done k |
    m2 := m.
    ok := 1.
    done := 0.
    k := 0.
    [ok and: [done not]] whileTrue: [((self isSmirror: m2) not or: [k > 64]) ifTrue: [ok := 0] ifFalse: [m2 = (Lisp at: ''st-smirror'') ifTrue: [done := 1] ifFalse: [(self oopAt: m2 i: 2) = (Lisp at: ''st-true'') ifTrue: [ok := 0] ifFalse: [m2 := self oopAt: m2 i: 0. k := k + 1]]]].
    ^ok
  ]
  SysRtVerify class >> vatsymsClass [
    <lisp: ''vatsyms-class''>
    <returns: ''Oop''>
    (Lisp at: ''cls-vatsyms'') = 0 ifTrue: [Lisp at: ''cls-vatsyms'' put: (Lisp call: ''find-class'' with: ''VatSymbols'')].
    ^(Lisp at: ''cls-vatsyms'')
  ]
  SysRtVerify class >> vatClass [
    <lisp: ''vat-class''>
    <returns: ''Oop''>
    (Lisp at: ''cls-vat'') = 0 ifTrue: [Lisp at: ''cls-vat'' put: (Lisp call: ''find-class'' with: ''Vat'')].
    ^(Lisp at: ''cls-vat'')
  ]
  SysRtVerify class >> isVatsyms: o [
    <lisp: ''vatsyms?''>
    <arg: #o type: ''Oop''>
    ^(self isPtr: o) and: [((self vatsymsClass) ~= 0) and: [(self oopClass: o) = (self vatsymsClass)]]
  ]
  SysRtVerify class >> isVat: o [
    <lisp: ''vat?''>
    <arg: #o type: ''Oop''>
    ^(self isPtr: o) and: [((self vatClass) ~= 0) and: [(self oopClass: o) = (self vatClass)]]
  ]
  SysRtVerify class >> activeVatSymbols [
    <lisp: ''active-vat-symbols''>
    <returns: ''Oop''>
    | v |
    v := Lisp call: ''proc-vat-of-active''.
    ((self isVat: v) and: [((self oopSize: v) > 0) and: [self isVatsyms: (self oopAt: v i: 0)]]) ifTrue: [^self oopAt: v i: 0].
    ^(0) as: ''Oop''
  ]
  SysRtVerify class >> vsymCmp: o s: s n: n [
    <lisp: ''vsym-cmp''>
    <arg: #o type: ''Oop''>
    | m c |
    m := self oopSize: o.
    c := Memory compare: o + 24 with: s count: (self min: m b: n).
    c ~= 0 ifTrue: [^c].
    ^m - n
  ]
  SysRtVerify class >> vsymImport: tb s: s n: n [
    <lisp: ''vsym-import''>
    <arg: #tb type: ''Oop''>
    <var: #found type: ''Oop''>
    <returns: ''Oop''>
    | a lo hi found mid c |
    a := self oopAt: tb i: 0.
    lo := 0.
    hi := 0.
    found := (0) as: ''Oop''.
    hi := (self oopSize: a) - 1.
    [found not and: [lo <= hi]] whileTrue: [mid := (lo + hi) quo: 2. c := self vsymCmp: (self oopAt: a i: mid) s: s n: n. c = 0 ifTrue: [found := self oopAt: a i: mid] ifFalse: [c < 0 ifTrue: [lo := mid + 1] ifFalse: [hi := mid - 1]]].
    ^found
  ]
  SysRtVerify class >> vsymRoom: tb n: n [
    <lisp: ''vsym-room''>
    <arg: #tb type: ''Oop''>
    ^(128 + n) + (8 * (self oopSize: (self oopAt: tb i: 1)))
  ]
  SysRtVerify class >> vsymIntern: tb s: s [
    <lisp: ''vsym-intern''>
    <returns: ''Oop''>
    <arg: #tb type: ''Oop''>
    <var: #found type: ''Oop''>
    | n imp p k i found o bigger j |
    n := SysRtBase strlen: s.
    imp := self vsymImport: tb s: s n: n.
    imp ifTrue: [^(imp) as: ''Oop''].
    p := self oopAt: tb i: 1.
    k := self intVal: (self oopAt: tb i: 2).
    i := 0.
    found := (0) as: ''Oop''.
    [found not and: [i < k]] whileTrue: [(self vsymCmp: (self oopAt: p i: i) s: s n: n) = 0 ifTrue: [found := self oopAt: p i: i]. i := i + 1].
    found ifTrue: [^(found) as: ''Oop''].
    o := Lisp call: ''oop-alloc'' with: (Lisp at: ''cls-symbol'') with: self fmtBytes with: n.
    SysRtBase memcpy: o + 24 src: s n: n.
    self freeze: o.
    k >= (self oopSize: p) ifTrue: [bigger := Lisp call: ''array-new'' with: (self max: 8 b: 2 * (self oopSize: p)). j := 0. [j < k] whileTrue: [Lisp call: ''oop-at-put!'' with: bigger with: j with: (self oopAt: p i: j). j := j + 1]. Lisp call: ''oop-at-put!'' with: tb with: 1 with: bigger. p := bigger].
    Lisp call: ''oop-at-put!'' with: p with: k with: o.
    Lisp call: ''oop-at-put!'' with: tb with: 2 with: (self stInt: k + 1).
    ^o
  ]
  SysRtVerify class >> isGlobalSymbol: o [
    <lisp: ''global-symbol?''>
    <arg: #o type: ''Oop''>
    | s |
    ^(self isPtr: o) and: [((self oopClass: o) = (Lisp at: ''cls-symbol'')) and: [((Lisp at: ''sym-table'') ~= 0) and: [s := Lisp call: ''oop-cstr'' with: o. (SysRtBase strlen: s) = (self oopSize: o) and: [(SysRtBase hashGet: (Lisp at: ''sym-table'') k: s) = o]]]]
  ]
  SysRtVerify class >> vsymNew: a [
    <lisp: ''vsym-new''>
    <returns: ''Oop''>
    <arg: #a type: ''Oop''>
    | ok i n imp k tb x j dup xs xn m imp2 j2 |
    ok := (self isPtr: a) and: [(self oopClass: a) = (Lisp at: ''cls-array'')].
    i := 0.
    ok ifTrue: [[ok and: [i < (self oopSize: a)]] whileTrue: [(self isGlobalSymbol: (self oopAt: a i: i)) not ifTrue: [ok := 0]. i := i + 1]].
    ok not ifTrue: [^(0) as: ''Oop''].
    n := self oopSize: a.
    imp := 0.
    k := 0.
    tb := 0.
    imp := Lisp call: ''array-new'' with: n.
    i := 0.
    [i < n] whileTrue: [x := self oopAt: a i: i. j := k. dup := 0. xs := Lisp call: ''oop-cstr'' with: x. xn := self oopSize: x. [j > 0 and: [(self vsymCmp: (self oopAt: imp i: j - 1) s: xs n: xn) > 0]] whileTrue: [j := j - 1]. (j > 0 and: [(self oopAt: imp i: j - 1) = x]) ifTrue: [dup := 1]. dup not ifTrue: [m := k. [m > j] whileTrue: [Lisp call: ''oop-at-put!'' with: imp with: m with: (self oopAt: imp i: m - 1). m := m - 1]. Lisp call: ''oop-at-put!'' with: imp with: j with: x. k := k + 1]. i := i + 1].
    imp2 := Lisp call: ''array-new'' with: k.
    j2 := 0.
    [j2 < k] whileTrue: [Lisp call: ''oop-at-put!'' with: imp2 with: j2 with: (self oopAt: imp i: j2). j2 := j2 + 1].
    tb := Lisp call: ''oop-alloc'' with: (self vatsymsClass) with: self fmtPtr with: (Lisp call: ''class-fixed'' with: (self vatsymsClass)).
    Lisp call: ''oop-at-put!'' with: tb with: 0 with: imp2.
    Lisp call: ''oop-at-put!'' with: tb with: 1 with: (Lisp call: ''array-new'' with: 8).
    Lisp call: ''oop-at-put!'' with: tb with: 2 with: (self stInt: 0).
    ^tb
  ]
  SysRtVerify class >> isVsymSubset: a b: b [
    <lisp: ''vsym-subset?''>
    <arg: #a type: ''Oop''>
    <arg: #b type: ''Oop''>
    | imp ok i x |
    ^(self isVatsyms: a) and: [(self isVatsyms: b) and: [a = b or: [imp := self oopAt: a i: 0. ok := 1. i := 0. [ok and: [i < (self oopSize: imp)]] whileTrue: [x := self oopAt: imp i: i. (self vsymImport: b s: (x + 24 as: ''Word'') n: (self oopSize: x)) ~= x ifTrue: [ok := 0]. i := i + 1]. ok]]]
  ]
  SysRtVerify class >> isVsymMayUse: tb [
    <lisp: ''vsym-may-use?''>
    <arg: #tb type: ''Oop''>
    ^(Lisp call: ''proc-vat-of-active'') = (Lisp at: ''st-nil'') or: [(Lisp at: ''st-in-vat'') and: [self isVsymSubset: tb b: (self activeVatSymbols)]]
  ]
  SysRtVerify class >> vsymPrim: n argc: argc [
    <lisp: ''vsym-prim!''>
    <var: #tb type: ''Oop''>
    | rcv tb tb2 tb3 c a k r i |
    rcv := self arg: argc i: 0.
    n = 310 ifTrue: [(rcv = (self vatsymsClass) and: [((Lisp call: ''class-fixed'' with: rcv) >= 3) and: [(self isPtr: (self arg: argc i: 1)) and: [(self oopClass: (self arg: argc i: 1)) = (Lisp at: ''cls-array'')]]]) ifTrue: [Lisp call: ''gc-ensure!'' with: 1024 + (24 * (self oopSize: (self arg: argc i: 1))). tb := self vsymNew: (self arg: argc i: 1). (tb = 0 or: [(self isVsymMayUse: tb) not]) ifTrue: [^0]. ^self primReturn: argc v: tb]. ^0].
    n = 311 ifTrue: [((self isVatsyms: rcv) and: [Lisp call: ''bytes-obj?'' with: (self arg: argc i: 1)]) ifTrue: [Lisp call: ''gc-ensure!'' with: (self vsymRoom: rcv n: (self oopSize: (self arg: argc i: 1))). tb2 := self arg: argc i: 0. ^self primReturn: argc v: (self vsymIntern: tb2 s: (Lisp call: ''oop-cstr'' with: (self arg: argc i: 1)))]. ^0].
    n = 312 ifTrue: [tb3 := self arg: argc i: 1. ((self isVat: rcv) and: [((self oopSize: rcv) > 0) and: [((self oopAt: rcv i: 0) = (Lisp at: ''st-nil'')) and: [(self isVatsyms: tb3) and: [self isVsymMayUse: tb3]]]]) ifTrue: [Lisp call: ''oop-at-put!'' with: rcv with: 0 with: tb3. ^self primReturn: argc v: rcv]. ^0].
    n = 313 ifTrue: [(Lisp call: ''bytes-obj?'' with: (self arg: argc i: 1)) ifTrue: [Lisp call: ''gc-ensure!'' with: 64 + (self oopSize: (self arg: argc i: 1)). ^self primReturn: argc v: (Lisp call: ''st-symbol'' with: (Lisp call: ''oop-cstr'' with: (self arg: argc i: 1)))]. ^0].
    n = 314 ifTrue: [((self isSmirrorOk: argc n: 2 c: rcv) and: [(Lisp call: ''class-obj?'' with: rcv) and: [((self oopClass: rcv) ~= (Lisp at: ''cls-metaclass'')) and: [(Lisp call: ''bytes-obj?'' with: (self arg: argc i: 1)) and: [((self isVfInherits: rcv a: (Lisp at: ''cls-context'')) not) and: [((self isVfInherits: rcv a: (self processClass)) not) and: [(((self smirrorClass) ~= 0 and: [self isVfInherits: rcv a: (self smirrorClass)]) not) and: [(((self vatsymsClass) ~= 0 and: [self isVfInherits: rcv a: (self vatsymsClass)]) not) and: [(((self capaClass) ~= 0 and: [self isVfInherits: rcv a: (self capaClass)]) not) and: [((self pcellClass) ~= 0 and: [self isVfInherits: rcv a: (self pcellClass)]) not]]]]]]]]]) ifTrue: [Lisp call: ''gc-ensure!'' with: 4096. Lisp at: ''class-private'' put: 1. c := Lisp call: ''class-define!'' with: (Lisp call: ''oop-cstr'' with: (self arg: argc i: 1)) with: (self arg: argc i: 0). Lisp at: ''class-private'' put: 0. ^self primReturn: argc v: c]. ^0].
    n = 317 ifTrue: [(Lisp at: ''gc-phase'') ~= 0 ifTrue: [Lisp call: ''gc-finish-cycle!'']. a := self arg: argc i: 1. ((Lisp call: ''proc-vat-of-active'') = (Lisp at: ''st-nil'') and: [(self isPtr: a) and: [((self oopClass: a) = (Lisp at: ''cls-array'')) and: [self isRtSpecs: a]]]) ifTrue: [k := self oopSize: a. Lisp call: ''rt-measure!'' with: a. Lisp call: ''gc-ensure!'' with: 64 + (8 * k). r := Lisp call: ''array-new'' with: k. i := 0. [i < k] whileTrue: [Lisp call: ''oop-at-put!'' with: r with: i with: (self stInt: (SysRtBase vecGet: (Lisp at: ''rt-out'') i: i)). i := i + 1]. ^self primReturn: argc v: r]. ^0].
    ^(Lisp at: ''prim-unknown'')
  ]
  SysRtVerify class >> rtMaskBit: x [
    <lisp: ''rt-mask-bit''>
    <arg: #x type: ''Oop''>
    ^1 << ((x >> 3) bitAnd: 63)
  ]
  SysRtVerify class >> isRtSpecs: a [
    <lisp: ''rt-specs?''>
    <arg: #a type: ''Oop''>
    | i ok sp |
    i := 0.
    ok := 1.
    [ok and: [i < (self oopSize: a)]] whileTrue: [sp := self oopAt: a i: i. ((self isInt: sp) or: [((self oopClass: sp) ~= (Lisp at: ''cls-array'')) or: [((self oopSize: sp) < 1) or: [(self isInt: (self oopAt: sp i: 0)) or: [(self oopClass: (self oopAt: sp i: 0)) ~= (self vatClass)]]]]) ifTrue: [ok := 0]. i := i + 1].
    ^ok
  ]
  SysRtVerify class >> rtFollow: v [
    <lisp: ''rt-follow''>
    <arg: #v type: ''Oop''>
    <var: #x type: ''Oop''>
    <returns: ''Oop''>
    | x |
    x := v.
    [(Memory at: x + 16) bitAnd: self metaReplaced] whileTrue: [x := (Memory at: x) as: ''Oop''].
    ^x
  ]
  SysRtVerify class >> rtOwner: x [
    <lisp: ''rt-owner''>
    <arg: #x type: ''Oop''>
    (((Lisp at: ''rt-mask'') bitAnd: (self rtMaskBit: x)) and: [SysRtBase hashHas: (Lisp at: ''rt-bound'') k: x]) ifTrue: [^SysRtBase hashGet: (Lisp at: ''rt-bound'') k: x].
    ^0
  ]
  SysRtVerify class >> isRtBlocked: x [
    <lisp: ''rt-blocked?''>
    <arg: #x type: ''Oop''>
    | o |
    (Lisp at: ''rt-phase'') = 1 ifTrue: [^(self rtOwner: x) ~= 0 or: [(Lisp at: ''rt-lref'') ~= 0 and: [(self oopClass: x) = (Lisp at: ''rt-lref'')]]].
    o := self rtOwner: x.
    ^(o ~= 0 and: [o ~= (Lisp at: ''rt-cur'')]) or: [(Lisp at: ''rt-lref'') ~= 0 and: [((self oopClass: x) = (Lisp at: ''rt-lref'')) and: [(self isImm: (self oopAt: x i: 2)) or: [(self rtOwner: (self oopAt: x i: 2)) ~= (Lisp at: ''rt-cur'')]]]]
  ]
  SysRtVerify class >> rtPush: v [
    <lisp: ''rt-push!''>
    <arg: #v type: ''Oop''>
    <var: #x type: ''Oop''>
    | x m |
    ((self isPtr: v) and: [v ~= 0]) ifTrue: [x := (self rtFollow: v) as: ''Oop''. m := Memory at: x + 16. ((m bitAnd: self metaMark) not and: [(self isRtBlocked: x) not]) ifTrue: [Memory at: x + 16 put: (m bitOr: self metaMark). SysRtBase vecPush: (Lisp at: ''rt-stack'') x: x. ^SysRtBase vecPush: (Lisp at: ''rt-seen'') x: x]. ^0].
    ^0
  ]
  SysRtVerify class >> rtRoot: v [
    <lisp: ''rt-root''>
    <arg: #v type: ''Oop''>
    <returns: ''Oop''>
    self rtPush: v.
    ^v
  ]
  SysRtVerify class >> rtFields: o [
    <lisp: ''rt-fields!''>
    <arg: #o type: ''Oop''>
    | i n |
    self rtPush: ((Memory at: o) as: ''Oop'').
    (self oopFmt: o) = self fmtPtr ifTrue: [i := 0. n := self oopSize: o. [i < n] whileTrue: [self rtPush: (self oopAt: o i: i). i := i + 1]. ^0].
    ^0
  ]
  SysRtVerify class >> rtDrain [
    <lisp: ''rt-drain!''>
    <var: #o type: ''Oop''>
    | total o |
    total := 0.
    [(Memory at: (Lisp at: ''rt-stack'') + 8) > 0] whileTrue: [o := (SysRtBase vecPop: (Lisp at: ''rt-stack'')) as: ''Oop''. total := total + ((Lisp call: ''heap-next'' with: o) - (o as: ''Word'')). self rtFields: o].
    ^total
  ]
  SysRtVerify class >> isRtVatProc: p v: v [
    <lisp: ''rt-vat-proc?''>
    <arg: #p type: ''Oop''>
    <arg: #v type: ''Oop''>
    ^(self isPtr: p) and: [((self oopClass: p) = (self processClass)) and: [((self oopSize: p) > (Lisp at: ''proc-vat'')) and: [(self oopAt: p i: (Lisp at: ''proc-vat'')) = v]]]
  ]
  SysRtVerify class >> rtBound: x k: k [
    <lisp: ''rt-bound!''>
    <returns: ''Oop''>
    <arg: #x type: ''Oop''>
    ((self isPtr: x) and: [(x ~= 0) and: [(self rtOwner: (self rtFollow: x)) = 0]]) ifTrue: [Lisp at: ''rt-mask'' put: ((Lisp at: ''rt-mask'') bitOr: (self rtMaskBit: (self rtFollow: x))). ^SysRtBase hashPut: (Lisp at: ''rt-bound'') k: (self rtFollow: x) v: k].
    ^(0) as: ''Oop''
  ]
  SysRtVerify class >> procNoteVat [
    <lisp: ''proc-note-vat!''>
    Lisp at: ''st-in-vat'' put: (Lisp call: ''proc-vat-of-active'') ~= (Lisp at: ''st-nil'')
  ]
  SysRtVerify class >> isVatDenied: n [
    <lisp: ''vat-denied?''>
    ^self primGenreOf: n
  ]
  SysRtVerify class >> vatDenyNote: n [
    <lisp: ''vat-deny-note!''>
    (Lisp at: ''vat-deny-logging'') ifTrue: [^Memory at: (Lisp at: ''vat-deny-counts'') + (n * 8) put: (Memory at: (Lisp at: ''vat-deny-counts'') + (n * 8)) + 1].
    ^0
  ]
  SysRtVerify class >> vatDenyLogPrim: argc [
    <lisp: ''vat-deny-log-prim!''>
    | k i a j |
    k := 0.
    i := 0.
    (Lisp at: ''vat-deny-counts'') = 0 ifTrue: [Lisp at: ''vat-deny-counts'' put: (SysRtBase xmalloc: 8 * (Lisp at: ''prim-max'')). Memory fill: (Lisp at: ''vat-deny-counts'') words: (Lisp at: ''prim-max'') with: 0].
    [i < (Lisp at: ''prim-max'')] whileTrue: [(Memory at: (Lisp at: ''vat-deny-counts'') + (i * 8)) > 0 ifTrue: [k := k + 1]. i := i + 1].
    Lisp call: ''gc-ensure!'' with: 64 + (16 * k).
    a := Lisp call: ''array-new'' with: 2 * k.
    j := 0.
    i := 0.
    [i < (Lisp at: ''prim-max'')] whileTrue: [(Memory at: (Lisp at: ''vat-deny-counts'') + (i * 8)) > 0 ifTrue: [self ctxAtPut: a i: j v: (self stInt: i). self ctxAtPut: a i: j + 1 v: (self stInt: (Memory at: (Lisp at: ''vat-deny-counts'') + (i * 8))). j := j + 2]. Memory at: (Lisp at: ''vat-deny-counts'') + (i * 8) put: 0. i := i + 1].
    Lisp at: ''vat-deny-logging'' put: (self arg: argc i: 1) = (Lisp at: ''st-true'').
    ^self primReturn: argc v: a
  ]
  SysRtVerify class >> capaClass [
    <lisp: ''capa-class''>
    <returns: ''Oop''>
    (Lisp at: ''cls-capa'') = 0 ifTrue: [Lisp at: ''cls-capa'' put: (Lisp call: ''find-class'' with: ''Capability'')].
    ^(Lisp at: ''cls-capa'')
  ]
  SysRtVerify class >> isCapa: o [
    <lisp: ''capa?''>
    <arg: #o type: ''Oop''>
    ^(self isPtr: o) and: [((self capaClass) ~= 0) and: [(self oopClass: o) = (self capaClass)]]
  ]
  SysRtVerify class >> isMethodVatCode: m [
    <lisp: ''method-vat-code?''>
    <arg: #m type: ''Oop''>
    ^(Memory at: m + 16) bitAnd: self metaVatcode
  ]
  SysRtVerify class >> methodMarkVatCode: m [
    <lisp: ''method-mark-vat-code!''>
    <arg: #m type: ''Oop''>
    ^Memory at: m + 16 put: ((Memory at: m + 16) bitOr: self metaVatcode)
  ]
  SysRtVerify class >> isCapaAllows: c k: k [
    <lisp: ''capa-allows?''>
    <var: #c2 type: ''Oop''>
    <arg: #c type: ''Oop''>
    | c2 bit ok done n |
    c2 := c.
    bit := 1 << k.
    ok := 1.
    done := 0.
    n := 0.
    (k < 1 or: [k >= self capaKindNever]) ifTrue: [ok := 0].
    [ok and: [done not]] whileTrue: [((self isCapa: c2) not or: [n > 64]) ifTrue: [ok := 0] ifFalse: [(self oopAt: c2 i: 2) = (Lisp at: ''st-true'') ifTrue: [ok := 0] ifFalse: [((self isInt: (self oopAt: c2 i: 1)) and: [((self intVal: (self oopAt: c2 i: 1)) bitAnd: bit) = 0]) ifTrue: [ok := 0] ifFalse: [c2 = (Lisp at: ''st-capa'') ifTrue: [done := 1] ifFalse: [c2 := self oopAt: c2 i: 0. n := n + 1]]]]].
    ^ok
  ]
  SysRtVerify class >> isCapaValid: c [
    <lisp: ''capa-valid?''>
    <var: #c2 type: ''Oop''>
    <arg: #c type: ''Oop''>
    | c2 ok done n |
    c2 := c.
    ok := 1.
    done := 0.
    n := 0.
    [ok and: [done not]] whileTrue: [((self isCapa: c2) not or: [n > 64]) ifTrue: [ok := 0] ifFalse: [(self oopAt: c2 i: 2) = (Lisp at: ''st-true'') ifTrue: [ok := 0] ifFalse: [c2 = (Lisp at: ''st-capa'') ifTrue: [done := 1] ifFalse: [c2 := self oopAt: c2 i: 0. n := n + 1]]]].
    ^ok
  ]
  SysRtVerify class >> capaMask: c [
    <lisp: ''capa-mask''>
    <var: #c2 type: ''Oop''>
    <arg: #c type: ''Oop''>
    | c2 m done n |
    c2 := c.
    m := self capaAllKinds.
    done := 0.
    n := 0.
    [m ~= 0 and: [done not]] whileTrue: [((self isCapa: c2) not or: [n > 64]) ifTrue: [m := 0] ifFalse: [(self oopAt: c2 i: 2) = (Lisp at: ''st-true'') ifTrue: [m := 0] ifFalse: [(self isInt: (self oopAt: c2 i: 1)) ifTrue: [m := m bitAnd: (self intVal: (self oopAt: c2 i: 1))]. c2 = (Lisp at: ''st-capa'') ifTrue: [done := 1] ifFalse: [c2 := self oopAt: c2 i: 0. n := n + 1]]]].
    ^m
  ]
  SysRtVerify class >> isCapGranted: k [
    <lisp: ''cap-granted?''>
    | c r m |
    ((Lisp at: ''st-capa'') = 0 or: [(k < 1) or: [k >= self capaKindNever]]) ifTrue: [^0].
    c := (Lisp at: ''ip-ctx'').
    r := -1.
    [r = -1] whileTrue: [((self isPtr: c) and: [(self oopClass: c) = (Lisp at: ''cls-context'')]) not ifTrue: [r := 0] ifFalse: [m := self oopAt: c i: self cMethod. ((self isPtr: m) and: [(self oopClass: m) = (Lisp at: ''cls-method'')]) not ifTrue: [r := 0] ifFalse: [(self isMethodVatCode: m) ifTrue: [r := 0] ifFalse: [((self oopAt: m i: self mPrim) = (self stInt: 345) and: [self isCapaAllows: (self oopAt: c i: self cRcv) k: k]) ifTrue: [r := 1] ifFalse: [c := self oopAt: c i: self cSender]]]]].
    ^r
  ]
  SysRtVerify class >> capaNew: parent kinds: kinds [
    <lisp: ''capa-new''>
    <returns: ''Oop''>
    <arg: #parent type: ''Oop''>
    <arg: #kinds type: ''Oop''>
    | o |
    o := Lisp call: ''oop-alloc'' with: (self capaClass) with: self fmtPtr with: (Lisp call: ''class-fixed'' with: (self capaClass)).
    Lisp call: ''oop-at-put!'' with: o with: 0 with: parent.
    Lisp call: ''oop-at-put!'' with: o with: 1 with: kinds.
    Lisp call: ''oop-at-put!'' with: o with: 2 with: (Lisp at: ''st-false'').
    ^o
  ]
  SysRtVerify class >> capaPrim: n argc: argc [
    <lisp: ''capa-prim!''>
    | rcv mask k |
    rcv := self arg: argc i: 0.
    n = 319 ifTrue: [(rcv ~= (self capaClass) or: [(Lisp call: ''class-fixed'' with: rcv) < 3]) ifTrue: [^0]. (Lisp at: ''st-capa-given'') ifTrue: [^self primReturn: argc v: (Lisp at: ''st-nil'')]. Lisp call: ''gc-ensure!'' with: 256. Lisp at: ''st-capa'' put: (self capaNew: (Lisp at: ''st-nil'') kinds: (Lisp at: ''st-nil'')). Lisp at: ''st-capa-given'' put: 1. ^self primReturn: argc v: (Lisp at: ''st-capa'')].
    n = 342 ifTrue: [mask := self arg: argc i: 1. ((self isCapa: rcv) and: [(self isCapaValid: rcv) and: [self isInt: mask]]) ifTrue: [Lisp call: ''gc-ensure!'' with: 256. ^self primReturn: argc v: (self capaNew: (self arg: argc i: 0) kinds: (self stInt: ((self intVal: (self arg: argc i: 1)) bitAnd: self capaAllKinds)))]. ^0].
    n = 343 ifTrue: [((self isCapa: rcv) and: [rcv ~= (Lisp at: ''st-capa'')]) ifTrue: [Lisp call: ''oop-at-put!'' with: rcv with: 2 with: (Lisp at: ''st-true''). ^self primReturn: argc v: rcv]. ^0].
    n = 344 ifTrue: [(self isCapa: rcv) ifTrue: [^self primReturn: argc v: (self stInt: (self capaMask: rcv))]. ^0].
    n = 345 ifTrue: [^0].
    n = 346 ifTrue: [((self isPtr: rcv) and: [(self oopClass: rcv) = (Lisp at: ''cls-method'')]) ifTrue: [self methodMarkVatCode: rcv. ^self primReturn: argc v: rcv]. ^0].
    n = 347 ifTrue: [((self isPtr: rcv) and: [(self oopClass: rcv) = (Lisp at: ''cls-method'')]) ifTrue: [^self primReturn: argc v: (self stBool: (self isMethodVatCode: rcv))]. ^0].
    n = 348 ifTrue: [k := self arg: argc i: 1. (self isInt: k) ifTrue: [^self primReturn: argc v: (self stBool: ((Lisp at: ''st-in-vat'') not or: [self isCapGranted: (self intVal: k)]))]. ^0].
    ^(Lisp at: ''prim-unknown'')
  ]
  SysRtVerify class >> pcellClass [
    <lisp: ''pcell-class''>
    <returns: ''Oop''>
    (Lisp at: ''cls-pcell'') = 0 ifTrue: [Lisp at: ''cls-pcell'' put: (Lisp call: ''find-class'' with: ''PortCell'')].
    ^(Lisp at: ''cls-pcell'')
  ]
  SysRtVerify class >> isPcell: o [
    <lisp: ''pcell?''>
    <arg: #o type: ''Oop''>
    ^(self isPtr: o) and: [(o ~= (Lisp at: ''st-nil'')) and: [((self pcellClass) ~= 0) and: [(self oopClass: o) = (self pcellClass)]]]
  ]
  SysRtVerify class >> procPortOf: p [
    <lisp: ''proc-port-of''>
    <returns: ''Oop''>
    <arg: #p type: ''Oop''>
    (p ~= 0 and: [(self oopSize: p) > self procPort]) ifTrue: [^self oopAt: p i: self procPort].
    ^(Lisp at: ''st-nil'')
  ]
  SysRtVerify class >> procPortCell [
    <lisp: ''proc-port-cell''>
    <returns: ''Oop''>
    ^self procPortOf: (Lisp at: ''ip-proc'')
  ]
  SysRtVerify class >> isPcellInChain: cell top: top [
    <lisp: ''pcell-in-chain?''>
    <var: #c type: ''Oop''>
    <arg: #cell type: ''Oop''>
    <arg: #top type: ''Oop''>
    | c r |
    c := top.
    r := 0.
    [r = 0 and: [self isPcell: c]] whileTrue: [c = cell ifTrue: [r := 1] ifFalse: [c := self oopAt: c i: 1]].
    ^r
  ]
  SysRtVerify class >> portEffectiveCell [
    <lisp: ''port-effective-cell''>
    <returns: ''Oop''>
    <var: #top type: ''Oop''>
    <var: #r type: ''Oop''>
    | top c r m k |
    top := self procPortCell.
    (self isPcell: top) not ifTrue: [^(Lisp at: ''st-nil'')].
    c := (Lisp at: ''ip-ctx'').
    r := (-1) as: ''Oop''.
    [r = -1] whileTrue: [((self isPtr: c) and: [(self oopClass: c) = (Lisp at: ''cls-context'')]) not ifTrue: [r := top] ifFalse: [m := self oopAt: c i: self cMethod. k := self oopAt: c i: self cRcv. ((self isPtr: m) and: [((self oopClass: m) = (Lisp at: ''cls-method'')) and: [((self oopAt: m i: self mPrim) = (self stInt: self pcellMarker)) and: [(self isPcell: k) and: [self isPcellInChain: k top: top]]]]) ifTrue: [r := self oopAt: k i: 1] ifFalse: [c := self oopAt: c i: self cSender]]].
    (self isPcell: r) ifTrue: [^r].
    ^(Lisp at: ''st-nil'')
  ]
  SysRtVerify class >> isPortWanted: n [
    <lisp: ''port-wanted?''>
    | g |
    ^(Lisp at: ''ports-used'') and: [g := self primGenreOf: n. g > 0 and: [(g < self capaKindNever) and: [((self procPortCell) ~= (Lisp at: ''st-nil'')) and: [self isPcell: (self portEffectiveCell)]]]]
  ]
  SysRtVerify class >> portDispatch: n argc: argc [
    <lisp: ''port-dispatch!''>
    | args i info |
    Lisp call: ''gc-ensure!'' with: 8 * (argc + 16).
    args := Lisp call: ''array-new'' with: argc.
    i := 0.
    [i < argc] whileTrue: [self ctxAtPut: args i: i v: (self arg: argc i: i + 1). i := i + 1].
    info := Lisp call: ''array-new'' with: 4.
    self ctxAtPut: info i: 0 v: (self stInt: n).
    self ctxAtPut: info i: 1 v: (Lisp at: ''prim-method'').
    self ctxAtPut: info i: 2 v: (self arg: argc i: 0).
    self ctxAtPut: info i: 3 v: args.
    Lisp at: ''ip-sp'' put: (Lisp at: ''ip-sp'') - (argc + 1).
    self push: (self portEffectiveCell).
    self push: info.
    Lisp call: ''send!'' with: (Lisp call: ''st-symbol'' with: ''dispatch:'') with: 1 with: 0.
    ^1
  ]
  SysRtVerify class >> pcellNew: port outer: outer imposed: imposed [
    <lisp: ''pcell-new''>
    <returns: ''Oop''>
    <arg: #port type: ''Oop''>
    <arg: #outer type: ''Oop''>
    | o |
    Lisp at: ''ports-used'' put: 1.
    o := Lisp call: ''oop-alloc'' with: (self pcellClass) with: self fmtPtr with: (Lisp call: ''class-fixed'' with: (self pcellClass)).
    self ctxAtPut: o i: 0 v: port.
    self ctxAtPut: o i: 1 v: outer.
    self ctxAtPut: o i: 2 v: (self stBool: imposed).
    ^o
  ]
  SysRtVerify class >> isProcFresh: p [
    <lisp: ''proc-fresh?''>
    <arg: #p type: ''Oop''>
    ^(Lisp call: ''proc-obj?'' with: p) and: [((Lisp call: ''proc-state'' with: p) = 4) and: [(self isPtr: (self oopAt: p i: 0)) and: [((self oopAt: (self oopAt: p i: 0) i: self cPc) = (self stInt: 0)) and: [(self oopAt: (self oopAt: p i: 0) i: 0) = (Lisp at: ''st-nil'')]]]]
  ]
  SysRtVerify class >> portTarget: p [
    <lisp: ''port-target''>
    <returns: ''Oop''>
    <arg: #p type: ''Oop''>
    p = (Lisp at: ''st-nil'') ifTrue: [^(Lisp at: ''ip-proc'')].
    ^p
  ]
  SysRtVerify class >> portPrim: n argc: argc [
    <lisp: ''port-prim!''>
    <var: #p type: ''Oop''>
    <var: #c3 type: ''Oop''>
    <var: #c2 type: ''Oop''>
    | rcv p c c2 c3 |
    rcv := self arg: argc i: 0.
    n = 351 ifTrue: [^0].
    n = 352 ifTrue: [p := self portTarget: (self arg: argc i: 2). (rcv = (self pcellClass) and: [((self arg: argc i: 1) ~= (Lisp at: ''st-nil'')) and: [(Lisp call: ''proc-obj?'' with: p) and: [((self oopSize: p) > self procPort) and: [(self arg: argc i: 2) = (Lisp at: ''st-nil'') or: [self isProcFresh: p]]]]]) ifTrue: [Lisp call: ''gc-ensure!'' with: 64. c := self pcellNew: (self arg: argc i: 1) outer: (self procPortOf: (self portTarget: (self arg: argc i: 2))) imposed: (self arg: argc i: 2) ~= (Lisp at: ''st-nil''). Lisp call: ''oop-at-put!'' with: (self portTarget: (self arg: argc i: 2)) with: self procPort with: c. ^self primReturn: argc v: (self arg: argc i: 1)]. ^0].
    n = 353 ifTrue: [c2 := self procPortCell. (rcv = (self pcellClass) and: [(self isPcell: c2) and: [((self oopAt: c2 i: 0) = (self arg: argc i: 1)) and: [(self oopAt: c2 i: 2) = (Lisp at: ''st-false'')]]]) ifTrue: [Lisp call: ''oop-at-put!'' with: (Lisp at: ''ip-proc'') with: self procPort with: (self oopAt: c2 i: 1). ^self primReturn: argc v: (self arg: argc i: 1)]. ^0].
    n = 354 ifTrue: [rcv = (self pcellClass) ifTrue: [c3 := self portEffectiveCell. ^self primReturn: argc v: ((self isPcell: c3) ifTrue: [self oopAt: c3 i: 0] ifFalse: [(Lisp at: ''st-nil'')])]. ^0].
    ^(Lisp at: ''prim-unknown'')
  ]
  SysRtVerify class >> isImm: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^o bitAnd: 3
  ]
  SysRtVerify class >> oopFmt: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(Memory at: o + 16) bitAnd: 3
  ]
  SysRtVerify class >> oopAt: o i: i [
    <inline>
    <arg: #o type: ''Oop''>
    <returns: ''Oop''>
    ^(Memory at: o + ((i + 3) * 8)) as: ''Oop''
  ]
  SysRtVerify class >> stBool: b [
    <inline>
    <returns: ''Oop''>
    ^b ifTrue: [Lisp at: ''st-true''] ifFalse: [Lisp at: ''st-false'']
  ]
  SysRtVerify class >> isPtr: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(o bitAnd: 3) not
  ]
  SysRtVerify class >> isInt: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^o bitAnd: 1
  ]
  SysRtVerify class >> oopByteAt: o i: i [
    <inline>
    <arg: #o type: ''Oop''>
    ^Memory u8At: (o + 24) + i
  ]
  SysRtVerify class >> ctxAtPut: o i: i v: v [
    <inline>
    <barrier>
    <arg: #o type: ''Oop''>
    <arg: #v type: ''Oop''>
    ^Memory at: o + ((i + 3) * 8) put: v
  ]
  SysRtVerify class >> max: a b: b [
    <inline>
    ^a > b ifTrue: [a] ifFalse: [b]
  ]
  SysRtVerify class >> intVal: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^o >> 1
  ]
  SysRtVerify class >> arg: argc i: i [
    <inline>
    <returns: ''Oop''>
    ^self oopAt: (Lisp at: ''ip-ctx'') i: (self argSlot: argc i: i)
  ]
  SysRtVerify class >> argSlot: argc i: i [
    <inline>
    ^(Lisp at: ''ip-sp'') - ((argc - i) + 1)
  ]
  SysRtVerify class >> push: v [
    <arg: #v type: ''Oop''>
    self ctxAtPut: (Lisp at: ''ip-ctx'') i: (Lisp at: ''ip-sp'') v: v.
    Lisp at: ''ip-sp'' put: (Lisp at: ''ip-sp'') + 1
  ]
  SysRtVerify class >> oopSize: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(Memory at: o + 16) >> 8
  ]
  SysRtVerify class >> min: a b: b [
    <inline>
    ^a < b ifTrue: [a] ifFalse: [b]
  ]
  SysRtVerify class >> isFloat: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(o bitAnd: 7) = 2
  ]
  SysRtVerify class >> oopClass: o [
    <inline>
    <arg: #o type: ''Oop''>
    <returns: ''Oop''>
    ^(o bitAnd: 3) = 0 ifTrue: [(Memory at: o) as: ''Oop''] ifFalse: [(o bitAnd: 1) = 1 ifTrue: [Lisp at: ''cls-smallint''] ifFalse: [Lisp at: ''cls-smallfloat'']]
  ]
  SysRtVerify class >> oopByteAtPut: o i: i v: v [
    <inline>
    <arg: #o type: ''Oop''>
    ^Memory u8At: (o + 24) + i put: v
  ]
  SysRtVerify class >> stInt: n [
    <inline>
    <returns: ''Oop''>
    ^((n << 1) bitOr: 1) as: ''Oop''
  ]
  SysRtVerify class >> primReturn: argc v: v [
    <inline>
    <arg: #v type: ''Oop''>
    Lisp at: ''ip-sp'' put: (Lisp at: ''ip-sp'') - (argc + 1).
    self push: v.
    ^1
  ]
  SysRtVerify class >> primTableSize [ <constant> ^512 ]
  SysRtVerify class >> clsSlots [ <constant> ^9 ]
  SysRtVerify class >> opStoreIvar [ <constant> ^10 ]
  SysRtVerify class >> mLines [ <constant> ^9 ]
  SysRtVerify class >> mNtemps [ <constant> ^1 ]
  SysRtVerify class >> opIrqReturn [ <constant> ^24 ]
  SysRtVerify class >> pcellMarker [ <constant> ^351 ]
  SysRtVerify class >> cRcv [ <constant> ^4 ]
  SysRtVerify class >> kPair [ <constant> ^2 ]
  SysRtVerify class >> opCount [ <constant> ^34 ]
  SysRtVerify class >> cPc [ <constant> ^1 ]
  SysRtVerify class >> opStoreGlobal [ <constant> ^11 ]
  SysRtVerify class >> opReturnTop [ <constant> ^17 ]
  SysRtVerify class >> metaFrozen [ <constant> ^8 ]
  SysRtVerify class >> cFixed [ <constant> ^6 ]
  SysRtVerify class >> opStoreIvarOf [ <constant> ^31 ]
  SysRtVerify class >> cSender [ <constant> ^0 ]
  SysRtVerify class >> clsFixed [ <constant> ^3 ]
  SysRtVerify class >> metaMark [ <constant> ^16 ]
  SysRtVerify class >> opPushOuter [ <constant> ^8 ]
  SysRtVerify class >> fmtBytes [ <constant> ^1 ]
  SysRtVerify class >> opSendSpecial [ <constant> ^28 ]
  SysRtVerify class >> metaVatcode [ <constant> ^128 ]
  SysRtVerify class >> opSend [ <constant> ^15 ]
  SysRtVerify class >> opPushGlobal [ <constant> ^7 ]
  SysRtVerify class >> opReturnSelf [ <constant> ^18 ]
  SysRtVerify class >> clsMethods [ <constant> ^1 ]
  SysRtVerify class >> metaReplaced [ <constant> ^32 ]
  SysRtVerify class >> opPushTemp [ <constant> ^5 ]
  SysRtVerify class >> opPushIvarOf [ <constant> ^30 ]
  SysRtVerify class >> opJumpFalse [ <constant> ^21 ]
  SysRtVerify class >> opJumpTrue [ <constant> ^22 ]
  SysRtVerify class >> opStoreTemp [ <constant> ^9 ]
  SysRtVerify class >> opIntArith [ <constant> ^33 ]
  SysRtVerify class >> mSize [ <constant> ^12 ]
  SysRtVerify class >> opDup [ <constant> ^14 ]
  SysRtVerify class >> cMethod [ <constant> ^3 ]
  SysRtVerify class >> opPop [ <constant> ^13 ]
  SysRtVerify class >> opFirstOptimized [ <constant> ^29 ]
  SysRtVerify class >> vatGcwork [ <constant> ^12 ]
  SysRtVerify class >> opSuperSend [ <constant> ^16 ]
  SysRtVerify class >> clsThis [ <constant> ^5 ]
  SysRtVerify class >> opReturnHome [ <constant> ^27 ]
  SysRtVerify class >> opBlockReturn [ <constant> ^19 ]
  SysRtVerify class >> metaUsed [ <constant> ^4 ]
  SysRtVerify class >> opStoreOuter [ <constant> ^12 ]
  SysRtVerify class >> opJump [ <constant> ^20 ]
  SysRtVerify class >> mNames [ <constant> ^10 ]
  SysRtVerify class >> mNargs [ <constant> ^0 ]
  SysRtVerify class >> opPushLit [ <constant> ^4 ]
  SysRtVerify class >> opDiscardReturn [ <constant> ^25 ]
  SysRtVerify class >> procPort [ <constant> ^15 ]
  SysRtVerify class >> capaAllKinds [ <constant> ^1022 ]
  SysRtVerify class >> opTestClass [ <constant> ^29 ]
  SysRtVerify class >> mStack [ <constant> ^2 ]
  SysRtVerify class >> mJit [ <constant> ^11 ]
  SysRtVerify class >> capaKindNever [ <constant> ^10 ]
  SysRtVerify class >> fmtFree [ <constant> ^3 ]
  SysRtVerify class >> mPrim [ <constant> ^7 ]
  SysRtVerify class >> vfChainMax [ <constant> ^64 ]
  SysRtVerify class >> opSendArith [ <constant> ^26 ]
  SysRtVerify class >> fmtWords [ <constant> ^2 ]
  SysRtVerify class >> fmtPtr [ <constant> ^0 ]
  SysRtVerify class >> opPushBlock [ <constant> ^23 ]
  SysRtVerify class >> clsSuper [ <constant> ^0 ]
  SysRtVerify class >> opPushIvar [ <constant> ^6 ]
  SysRtVerify class >> primRetire: n name: name [
    <lisp: ''prim-retire!''>
    (Lisp at: ''prim-retired'') = 0 ifTrue: [Lisp at: ''prim-retired'' put: (SysRtBase vecNew)].
    SysRtBase vecPush: (Lisp at: ''prim-retired'') x: n.
    ^SysRtBase vecPush: (Lisp at: ''prim-retired'') x: name
  ]
  SysRtVerify class >> rtMeasure: a [
    <lisp: ''rt-measure!''>
    <arg: #a type: ''Oop''>
    | i sp j i2 sp2 j2 i3 n o |
    (Lisp at: ''rt-stack'') = 0 ifTrue: [Lisp at: ''rt-stack'' put: (SysRtBase vecNew)].
    (Lisp at: ''rt-out'') = 0 ifTrue: [Lisp at: ''rt-out'' put: (SysRtBase vecNew)].
    (Lisp at: ''rt-seen'') = 0 ifTrue: [Lisp at: ''rt-seen'' put: (SysRtBase vecNew)].
    Memory at: (Lisp at: ''rt-seen'') + 8 put: 0.
    Lisp at: ''rt-mask'' put: 0.
    Memory at: (Lisp at: ''rt-stack'') + 8 put: 0.
    Memory at: (Lisp at: ''rt-out'') + 8 put: 0.
    Lisp at: ''rt-bound'' put: (SysRtBase hashNew: 0).
    Lisp at: ''rt-lref'' put: (Lisp call: ''find-class'' with: ''LightRef'').
    i := 0.
    [i < (self oopSize: a)] whileTrue: [sp := self oopAt: a i: i. j := 0. [j < (self oopSize: sp)] whileTrue: [self rtBound: (self oopAt: sp i: j) k: i + 1. j := j + 1]. j := 0. [j < (self oopSize: (Lisp at: ''st-procs''))] whileTrue: [(self isRtVatProc: (self oopAt: (Lisp at: ''st-procs'') i: j) v: (self oopAt: sp i: 0)) ifTrue: [self rtBound: (self oopAt: (Lisp at: ''st-procs'') i: j) k: i + 1]. j := j + 1]. i := i + 1].
    Lisp at: ''rt-phase'' put: 1.
    Lisp call: ''gc-map-roots!'' with: #rtRoot:.
    self rtDrain.
    Lisp at: ''rt-phase'' put: 2.
    i2 := 0.
    [i2 < (self oopSize: a)] whileTrue: [sp2 := self oopAt: a i: i2. j2 := 0. Lisp at: ''rt-cur'' put: i2 + 1. [j2 < (self oopSize: sp2)] whileTrue: [self rtPush: (self oopAt: sp2 i: j2). j2 := j2 + 1]. j2 := 0. [j2 < (self oopSize: (Lisp at: ''st-procs''))] whileTrue: [(self isRtVatProc: (self oopAt: (Lisp at: ''st-procs'') i: j2) v: (self oopAt: sp2 i: 0)) ifTrue: [self rtPush: (self oopAt: (Lisp at: ''st-procs'') i: j2)]. j2 := j2 + 1]. SysRtBase vecPush: (Lisp at: ''rt-out'') x: (self rtDrain). i2 := i2 + 1].
    Lisp at: ''rt-bound'' put: 0.
    i3 := 0.
    n := Memory at: (Lisp at: ''rt-seen'') + 8.
    [i3 < n] whileTrue: [o := SysRtBase vecGet: (Lisp at: ''rt-seen'') i: i3. Memory at: o + 16 put: ((Memory at: o + 16) bitAnd: (-1 - self metaMark)). i3 := i3 + 1].
    ^Memory at: (Lisp at: ''rt-seen'') + 8 put: 0
  ]

  SysRtVerify class >> methLit: m i: i [
    <lisp: ''meth-lit''>
    <arg: #m type: ''Oop''>
    <returns: ''Oop''>
    ^self oopAt: (self methLits: m) i: i
  ]
  SysRtVerify class >> opDelta: op y: y [
    <lisp: ''op-delta''>
    op <= self opPushOuter ifTrue: [^1].
    op = self opPushBlock ifTrue: [^1].
    (op = self opTestClass or: [(op = self opPushIvarOf) or: [op = self opPushContext]]) ifTrue: [^1].
    op = self opPop ifTrue: [^-1].
    op = self opDup ifTrue: [^1].
    (op = self opSend or: [(op = self opSuperSend) or: [op = self opSendSpecial]]) ifTrue: [^0 - y].
    (op = self opSendArith or: [op = self opIntArith]) ifTrue: [^-1].
    (op = self opReturnTop or: [op = self opBlockReturn]) ifTrue: [^-1].
    (op = self opJumpFalse or: [op = self opJumpTrue]) ifTrue: [^-1].
    ^0
  ]
  SysRtVerify class >> opKind: op [
    <lisp: ''op-kind''>
    ^SysRtBase vecGet: (Lisp at: ''op-kinds'') i: op
  ]
  SysRtVerify class >> opLength: op [
    <lisp: ''op-length''>
    | k |
    k := self opKind: op.
    k = self kNone ifTrue: [^1].
    k = self kByte ifTrue: [^2].
    ^3
  ]
  SysRtVerify class >> opName: op [
    <lisp: ''op-name''>
    ^SysRtBase vecGet: (Lisp at: ''op-names'') i: op
  ]
  SysRtVerify class >> kNone [ <constant> ^0 ]
  SysRtVerify class >> kByte [ <constant> ^1 ]
  SysRtVerify class >> opPushContext [ <constant> ^32 ]
  SysRtVerify class >> methLits: m [
    <inline>
    <arg: #m type: ''Oop''>
    <returns: ''Oop''>
    ^self oopAt: m i: 3
  ]

  SysRtVerify class >> methCode: m [
    <inline>
    <arg: #m type: ''Oop''>
    <returns: ''Oop''>
    ^self oopAt: m i: 4
  ]
  SysRtVerify class >> methNargs: m [
    <inline>
    <arg: #m type: ''Oop''>
    ^self intVal: (self oopAt: m i: 0)
  ]
  SysRtVerify class >> methNtemps: m [
    <inline>
    <arg: #m type: ''Oop''>
    ^self intVal: (self oopAt: m i: 1)
  ]
  SysRtVerify class >> methOwner: m [
    <inline>
    <arg: #m type: ''Oop''>
    <returns: ''Oop''>
    ^self oopAt: m i: 6
  ]
  SysRtVerify class >> methPrim: m [
    <inline>
    <arg: #m type: ''Oop''>
    ^self intVal: (self oopAt: m i: 7)
  ]
  SysRtVerify class >> methSel: m [
    <inline>
    <arg: #m type: ''Oop''>
    <returns: ''Oop''>
    ^self oopAt: m i: 5
  ]
  SysRtVerify class >> methStack: m [
    <inline>
    <arg: #m type: ''Oop''>
    ^self intVal: (self oopAt: m i: 2)
  ]
  SysRtVerify class >> asmNew: nargs ntemps: ntemps [
    <lisp: ''asm-new''>
    | a |
    a := SysRtBase ralloc: 64.
    Memory at: a + 0 put: nargs.
    Memory at: a + 8 put: ntemps.
    Memory at: a + 16 put: (SysRtBase rsbNew).
    Memory at: a + 24 put: (SysRtBase rvecNew).
    Memory at: a + 32 put: 0.
    Memory at: a + 40 put: 0.
    Memory at: a + 48 put: (SysRtBase rvecNew).
    Memory at: a + 56 put: (SysRtBase rvecNew).
    ^a
  ]
  SysRtVerify class >> asmLit: a o: o [
    <lisp: ''asm-lit!''>
    | v i found |
    v := Memory at: a + 24.
    i := 0.
    found := -1.
    [i < (Memory at: v + 8)] whileTrue: [(SysRtBase vecGet: v i: i) = o ifTrue: [found := i]. i := i + 1].
    found < 0 ifTrue: [^SysRtBase vecPush: v x: o].
    ^found
  ]
  SysRtVerify class >> asmOp: a op: op x: x y: y [
    <lisp: ''asm-op!''>
    | k c pos |
    k := Lisp call: ''op-kind'' with: op.
    c := Memory at: a + 16.
    SysRtBase sbPutc: c c: op.
    pos := SysRtBase sbLen: c.
    k = self kByte ifTrue: [SysRtBase sbPutc: c c: x] ifFalse: [k = self kPair ifTrue: [SysRtBase sbPutc: c c: x. SysRtBase sbPutc: c c: y] ifFalse: [k = self kAddr ifTrue: [SysRtBase sbPutc: c c: (x bitAnd: 255). SysRtBase sbPutc: c c: x >> 8]]].
    Memory at: a + 32 put: (Memory at: a + 32) + (Lisp call: ''op-delta'' with: op with: y).
    (Memory at: a + 32) > (Memory at: a + 40) ifTrue: [Memory at: a + 40 put: (Memory at: a + 32)].
    ^pos
  ]
  SysRtVerify class >> asmReserve: a n: n [
    <lisp: ''asm-reserve!''>
    n > (Memory at: a + 40) ifTrue: [^Memory at: a + 40 put: n].
    ^0
  ]
  SysRtVerify class >> asmFinish: a sel: sel owner: owner [
    <lisp: ''asm-finish!''>
    <returns: ''Oop''>
    <arg: #sel type: ''Oop''>
    <arg: #owner type: ''Oop''>
    | m code lits lines names i nm |
    m := Lisp call: ''oop-alloc'' with: (Lisp at: ''cls-method'') with: self fmtPtr with: self mSize.
    code := Lisp call: ''new-sized'' with: (Lisp at: ''cls-bytearray'') with: (self asmPc: a).
    lits := Lisp call: ''array-new'' with: (Memory at: (Memory at: a + 24) + 8).
    lines := Lisp call: ''array-new'' with: (Memory at: (Memory at: a + 48) + 8).
    names := Lisp call: ''array-new'' with: (Memory at: (Memory at: a + 56) + 8).
    i := 0.
    [i < (Memory at: (Memory at: a + 48) + 8)] whileTrue: [self oopAtPut: lines i: i v: (self stInt: (SysRtBase vecGet: (Memory at: a + 48) i: i)). i := i + 1].
    i := 0.
    [i < (Memory at: (Memory at: a + 56) + 8)] whileTrue: [nm := SysRtBase vecGet: (Memory at: a + 56) i: i. self oopAtPut: names i: i v: (nm ifTrue: [Lisp call: ''st-string'' with: nm] ifFalse: [(Lisp at: ''st-nil'')]). i := i + 1].
    i := 0.
    SysRtBase memcpy: code + 24 src: (Memory at: (Memory at: a + 16) + 0) n: (self asmPc: a).
    [i < (Memory at: (Memory at: a + 24) + 8)] whileTrue: [self oopAtPut: lits i: i v: ((SysRtBase vecGet: (Memory at: a + 24) i: i) as: ''Oop''). i := i + 1].
    self oopAtPut: m i: self mNargs v: (self stInt: (Memory at: a + 0)).
    self oopAtPut: m i: self mNtemps v: (self stInt: (Memory at: a + 8)).
    self oopAtPut: m i: self mStack v: (self stInt: (Memory at: a + 40) + 2).
    self oopAtPut: m i: self mLits v: lits.
    self oopAtPut: m i: self mCode v: code.
    self oopAtPut: m i: self mSel v: sel.
    self oopAtPut: m i: self mOwner v: owner.
    self oopAtPut: m i: self mPrim v: (self stInt: 0).
    self oopAtPut: m i: self mSource v: (Lisp at: ''st-nil'').
    self oopAtPut: m i: self mLines v: lines.
    self oopAtPut: m i: self mNames v: names.
    ^m
  ]
  SysRtVerify class >> asmPc: a [
    <lisp: ''asm-pc''>
    ^SysRtBase sbLen: (Memory at: a + 16)
  ]
  SysRtVerify class >> oopAtPut: o i: i v: v [
    <inline>
    <barrier>
    <arg: #o type: ''Oop''>
    <arg: #v type: ''Oop''>
    | p |
    p := o + (24 + (8 * i)).
    Memory at: p put: v.
    ^Lisp call: ''wb-at!'' with: o with: p with: v
  ]
  SysRtVerify class >> mLits [ <constant> ^3 ]
  SysRtVerify class >> mSource [ <constant> ^8 ]
  SysRtVerify class >> mCode [ <constant> ^4 ]
  SysRtVerify class >> mSel [ <constant> ^5 ]
  SysRtVerify class >> mOwner [ <constant> ^6 ]
  SysRtVerify class >> kAddr [ <constant> ^3 ]

]' ]
  "40-prims.lisp et 45-prims2.lisp : primitives de base (arithmétique, chaînes, tableaux, objets) ; run-prim2! ajoutée à l''étape 10a (#310)"
  SysRuntime class >> primsSource [ ^'SysModule subclass: SysRtPrims [
  SysRtPrims class >> isFitsInt: r [
    <lisp: ''fits-int?''>
    ^((r << 1) >> 1) = r
  ]
  SysRtPrims class >> floorDiv: a b: b [
    <lisp: ''floor-div''>
    | q |
    q := a quo: b.
    ((a rem: b) ~= 0 and: [(a < 0) ~= (b < 0)]) ifTrue: [^q - 1].
    ^q
  ]
  SysRtPrims class >> floorMod: a b: b [
    <lisp: ''floor-mod''>
    ^a - (b * (self floorDiv: a b: b))
  ]
  SysRtPrims class >> intMul: a b: b [
    <lisp: ''int-mul''>
    <returns: ''Oop''>
    | r |
    r := (a * b) ifOverflow: [-9223372036854775808].
    (self isFitsInt: r) ifTrue: [^self stInt: r].
    ^(0) as: ''Oop''
  ]
  SysRtPrims class >> intResult: r [
    <lisp: ''int-result''>
    <returns: ''Oop''>
    (self isFitsInt: r) ifTrue: [^self stInt: r].
    ^(0) as: ''Oop''
  ]
  SysRtPrims class >> primInt: n a: a b: b [
    <lisp: ''prim-int''>
    <returns: ''Oop''>
    | r r2 r3 |
    n = 1 ifTrue: [r := a + b. (self isFitsInt: r) ifTrue: [^self stInt: r]. ^(0) as: ''Oop''].
    n = 2 ifTrue: [r2 := a - b. (self isFitsInt: r2) ifTrue: [^self stInt: r2]. ^(0) as: ''Oop''].
    n = 3 ifTrue: [^self intMul: a b: b].
    n = 4 ifTrue: [b = 0 ifTrue: [^(0) as: ''Oop'']. ^self intResult: (self floorDiv: a b: b)].
    n = 5 ifTrue: [b = 0 ifTrue: [^(0) as: ''Oop'']. ^self stInt: (self floorMod: a b: b)].
    n = 6 ifTrue: [^self stBool: a < b].
    n = 7 ifTrue: [^self stBool: a > b].
    n = 8 ifTrue: [^self stBool: a <= b].
    n = 9 ifTrue: [^self stBool: a >= b].
    n = 10 ifTrue: [^self stBool: a = b].
    n = 11 ifTrue: [^self stBool: a ~= b].
    n = 12 ifTrue: [^self stInt: (a bitAnd: b)].
    n = 13 ifTrue: [^self stInt: (a bitOr: b)].
    n = 14 ifTrue: [^self stInt: (a bitXor: b)].
    n = 15 ifTrue: [b <= -63 ifTrue: [^self stInt: (a < 0 ifTrue: [-1] ifFalse: [0])]. b < 0 ifTrue: [^self stInt: a >> (0 - b)]. b > 62 ifTrue: [^(0) as: ''Oop'']. r3 := a << b. (r3 >> b) = a ifTrue: [(self isFitsInt: r3) ifTrue: [^self stInt: r3]. ^(0) as: ''Oop'']. ^(0) as: ''Oop''].
    n = 16 ifTrue: [b = 0 ifTrue: [^(0) as: ''Oop'']. ^self intResult: (a quo: b)].
    ^(0) as: ''Oop''
  ]
  SysRtPrims class >> indexedSlot: o i: i [
    <lisp: ''indexed-slot''>
    <arg: #o type: ''Oop''>
    <arg: #i type: ''Oop''>
    | fixed |
    (self isImm: o) ifTrue: [^-1].
    fixed := (self oopFmt: o) = self fmtBytes ifTrue: [0] ifFalse: [Lisp call: ''class-fixed'' with: (self oopClass: o)].
    ((self isInt: i) and: [((self intVal: i) >= 1) and: [(self intVal: i) <= ((self oopSize: o) - fixed)]]) ifTrue: [^fixed + ((self intVal: i) - 1)].
    ^-1
  ]
  SysRtPrims class >> putInt: n [
    <lisp: ''put-int''>
    n < 0 ifTrue: [Lisp call: ''st-putc'' with: 45. ^self putInt: 0 - n].
    n >= 10 ifTrue: [self putInt: (n quo: 10)].
    ^Lisp call: ''st-putc'' with: 48 + (n rem: 10)
  ]
  SysRtPrims class >> runPrimFast: n argc: argc [
    <lisp: ''run-prim-fast!''>
    <var: #r type: ''Oop''>
    | rcv r o o2 s s2 v |
    rcv := self arg: argc i: 0.
    n < 20 ifTrue: [((self isInt: rcv) and: [self isInt: (self arg: argc i: 1)]) ifTrue: [r := self primInt: n a: (self intVal: rcv) b: (self intVal: (self arg: argc i: 1)). r ifTrue: [^self primReturn: argc v: r]. ^0]. ^0].
    n = 20 ifTrue: [^self primReturn: argc v: (self stBool: rcv = (self arg: argc i: 1))].
    n = 21 ifTrue: [^self primReturn: argc v: (self oopClass: (argc = 1 ifTrue: [self arg: argc i: 1] ifFalse: [rcv]))].
    n = 22 ifTrue: [o := argc = 1 ifTrue: [self arg: argc i: 1] ifFalse: [rcv]. (self isImm: o) ifTrue: [^0]. ^self primReturn: argc v: (self stInt: (self oopSize: o) - ((self oopFmt: o) = self fmtBytes ifTrue: [0] ifFalse: [Lisp call: ''class-fixed'' with: (self oopClass: o)]))].
    n = 23 ifTrue: [o2 := argc = 2 ifTrue: [self arg: argc i: 2] ifFalse: [rcv]. s := self indexedSlot: o2 i: (self arg: argc i: 1). s < 0 ifTrue: [^0]. (self oopFmt: o2) = self fmtBytes ifTrue: [^self primReturn: argc v: (self stInt: (self oopByteAt: o2 i: s))]. (self oopFmt: o2) = self fmtWords ifTrue: [^self primReturn: argc v: (self stInt: ((self oopAt: o2 i: s) as: ''Word''))]. ^self primReturn: argc v: (self oopAt: o2 i: s)].
    n = 24 ifTrue: [s2 := (Lisp call: ''frozen?'' with: rcv) ifTrue: [-1] ifFalse: [self indexedSlot: rcv i: (self arg: argc i: 1)]. v := self arg: argc i: 2. s2 >= 0 ifTrue: [Lisp call: ''barrier!'' with: rcv]. s2 < 0 ifTrue: [^0]. (self oopFmt: rcv) = self fmtBytes ifTrue: [((self isInt: v) and: [((self intVal: v) >= 0) and: [(self intVal: v) <= 255]]) ifTrue: [self oopByteAtPut: rcv i: s2 v: (self intVal: v). ^self primReturn: argc v: v]. ^0]. (self oopFmt: rcv) = self fmtWords ifTrue: [(self isInt: v) ifTrue: [Lisp call: ''oop-at-put!'' with: rcv with: s2 with: (self intVal: v). ^self primReturn: argc v: v]. ^0]. Lisp call: ''oop-at-put!'' with: rcv with: s2 with: v. ^self primReturn: argc v: v].
    ^0
  ]
  SysRtPrims class >> runPrim: n argc: argc [
    <lisp: ''run-prim!''>
    | rcv sel j k bytes |
    rcv := self arg: argc i: 0.
    n caseOf: {[#(0 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24)] -> [^self runPrimFast: n argc: argc]. [#(27 28 29)] -> [sel := self arg: argc i: 1. j := 2. [j <= argc] whileTrue: [Lisp call: ''oop-at-put!'' with: (Lisp at: ''ip-ctx'') with: (self argSlot: argc i: j - 1) with: (self arg: argc i: j). j := j + 1]. Lisp at: ''ip-sp'' put: (Lisp at: ''ip-sp'') - 1. Lisp call: ''send!'' with: sel with: argc - 1 with: 0. ^1]. [40] -> [(Lisp call: ''runtime-made-class?'' with: rcv) ifTrue: [^0]. (Lisp call: ''gc-ensure-bounded!'' with: 24 + (8 * (Lisp call: ''class-fixed'' with: rcv))) ifTrue: [^self primReturn: argc v: (Lisp call: ''new-instance'' with: (self arg: argc i: 0))]. ^0]. [41] -> [k := self arg: argc i: 1. ((self isInt: k) and: [((self intVal: k) >= 0) and: [((self intVal: k) < 1000000000) and: [(Lisp call: ''runtime-made-class?'' with: rcv) not]]]) ifTrue: [bytes := self newSizeBytes: rcv n: (self intVal: k). ((Lisp at: ''budgets-on'') and: [Lisp call: ''alloc-over?'' with: bytes]) ifTrue: [Sys raise: (Lisp at: ''quota-vector''). ^0]. (self isNewTooBig: bytes) ifTrue: [^0]. (Lisp call: ''gc-ensure-bounded!'' with: bytes) = 0 ifTrue: [^0]. ^self primReturn: argc v: (Lisp call: ''new-sized'' with: (self arg: argc i: 0) with: (self intVal: (self arg: argc i: 1)))]. ^0]. [50] -> [(self isInt: (self arg: argc i: 1)) ifTrue: [Lisp call: ''st-putc'' with: (self intVal: (self arg: argc i: 1)). ^self primReturn: argc v: rcv]. ^0]. [51] -> [(self isInt: (self arg: argc i: 1)) ifTrue: [self putInt: (self intVal: (self arg: argc i: 1)). ^self primReturn: argc v: rcv]. ^0]} otherwise: [^(Lisp at: ''prim-unknown'')]
  ]
  SysRtPrims class >> newSizeBytes: c n: n [
    <lisp: ''new-size-bytes''>
    <arg: #c type: ''Oop''>
    (Lisp call: ''class-fmt'' with: c) = self fmtBytes ifTrue: [^24 + (8 * ((((Lisp call: ''class-fixed'' with: c) + n) + 7) >> 3))].
    ^24 + (8 * ((Lisp call: ''class-fixed'' with: c) + n))
  ]
  SysRtPrims class >> isNewTooBig: bytes [
    <lisp: ''new-too-big?''>
    ^bytes > ((Lisp at: ''sth-max'') - (Lisp at: ''sth-base''))
  ]
  SysRtPrims class >> defPrim: c sel: sel nargs: nargs n: n [
    <lisp: ''def-prim!''>
    <arg: #c type: ''Oop''>
    ^Lisp call: ''method-install!'' with: c with: (Lisp call: ''st-symbol'' with: sel) with: (Lisp call: ''make-prim-method'' with: nargs with: n with: (Lisp call: ''st-symbol'' with: sel) with: c)
  ]
  SysRtPrims class >> installPrims [
    <lisp: ''install-prims!''>
    self defPrim: (Lisp at: ''cls-smallint'') sel: ''+'' nargs: 1 n: 1.
    self defPrim: (Lisp at: ''cls-smallint'') sel: ''-'' nargs: 1 n: 2.
    self defPrim: (Lisp at: ''cls-smallint'') sel: ''*'' nargs: 1 n: 3.
    self defPrim: (Lisp at: ''cls-smallint'') sel: ''//'' nargs: 1 n: 4.
    self defPrim: (Lisp at: ''cls-smallint'') sel: ''\\'' nargs: 1 n: 5.
    self defPrim: (Lisp at: ''cls-smallint'') sel: ''<'' nargs: 1 n: 6.
    self defPrim: (Lisp at: ''cls-smallint'') sel: ''>'' nargs: 1 n: 7.
    self defPrim: (Lisp at: ''cls-smallint'') sel: ''<='' nargs: 1 n: 8.
    self defPrim: (Lisp at: ''cls-smallint'') sel: ''>='' nargs: 1 n: 9.
    self defPrim: (Lisp at: ''cls-smallint'') sel: ''='' nargs: 1 n: 10.
    self defPrim: (Lisp at: ''cls-smallint'') sel: ''~='' nargs: 1 n: 11.
    self defPrim: (Lisp at: ''cls-smallint'') sel: ''bitAnd:'' nargs: 1 n: 12.
    self defPrim: (Lisp at: ''cls-smallint'') sel: ''bitOr:'' nargs: 1 n: 13.
    self defPrim: (Lisp at: ''cls-smallint'') sel: ''bitXor:'' nargs: 1 n: 14.
    self defPrim: (Lisp at: ''cls-smallint'') sel: ''bitShift:'' nargs: 1 n: 15.
    self defPrim: (Lisp at: ''cls-smallint'') sel: ''quo:'' nargs: 1 n: 16.
    self defPrim: (Lisp at: ''cls-object'') sel: ''=='' nargs: 1 n: 20.
    self defPrim: (Lisp at: ''cls-object'') sel: ''class'' nargs: 0 n: 21.
    self defPrim: (Lisp at: ''cls-object'') sel: ''basicSize'' nargs: 0 n: 22.
    self defPrim: (Lisp at: ''cls-object'') sel: ''basicAt:'' nargs: 1 n: 23.
    self defPrim: (Lisp at: ''cls-object'') sel: ''basicAt:put:'' nargs: 2 n: 24.
    self defPrim: (Lisp at: ''cls-object'') sel: ''perform:'' nargs: 1 n: 27.
    self defPrim: (Lisp at: ''cls-object'') sel: ''perform:with:'' nargs: 2 n: 28.
    self defPrim: (Lisp at: ''cls-object'') sel: ''perform:with:with:'' nargs: 3 n: 29.
    self defPrim: (Lisp at: ''cls-class'') sel: ''basicNew'' nargs: 0 n: 40.
    self defPrim: (Lisp at: ''cls-class'') sel: ''basicNew:'' nargs: 1 n: 41.
    self defPrim: (Lisp at: ''cls-object'') sel: ''primPutChar:'' nargs: 1 n: 50.
    ^self defPrim: (Lisp at: ''cls-object'') sel: ''primPrintInt:'' nargs: 1 n: 51
  ]
  SysRtPrims class >> oopCstr: o [
    <lisp: ''oop-cstr''>
    <arg: #o type: ''Oop''>
    (Lisp at: ''tmp-sb'') = 0 ifTrue: [Lisp at: ''tmp-sb'' put: (SysRtBase sbNew)].
    SysRtBase sbReset: (Lisp at: ''tmp-sb'').
    SysRtBase sbPutn: (Lisp at: ''tmp-sb'') p: o + 24 k: (self oopSize: o).
    ^SysRtBase sbStr: (Lisp at: ''tmp-sb'')
  ]
  SysRtPrims class >> isBytesObj: o [
    <lisp: ''bytes-obj?''>
    <arg: #o type: ''Oop''>
    ^(self isPtr: o) and: [(self oopFmt: o) = self fmtBytes]
  ]
  SysRtPrims class >> bytesHash: o [
    <lisp: ''bytes-hash''>
    <arg: #o type: ''Oop''>
    ^(Memory hash: o + 24 count: (self oopSize: o)) bitAnd: 1073741823
  ]
  SysRtPrims class >> isBytesEqual: a b: b [
    <lisp: ''bytes-equal?''>
    <arg: #b type: ''Oop''>
    <arg: #a type: ''Oop''>
    ^(self oopClass: a) = (self oopClass: b) and: [((self oopSize: a) = (self oopSize: b)) and: [(Memory compare: a + 24 with: b + 24 count: (self oopSize: a)) = 0]]
  ]
  SysRtPrims class >> isClassObj: o [
    <lisp: ''class-obj?''>
    <arg: #o type: ''Oop''>
    ^(self isPtr: o) and: [(self oopClass: o) = (Lisp at: ''cls-metaclass'') or: [(self oopClass: (self oopClass: o)) = (Lisp at: ''cls-metaclass'')]]
  ]
  SysRtPrims class >> fixedOf: o [
    <lisp: ''fixed-of''>
    <arg: #o type: ''Oop''>
    (self oopFmt: o) = self fmtBytes ifTrue: [^0].
    ^Lisp call: ''class-fixed'' with: (self oopClass: o)
  ]
  SysRtPrims class >> copyElements: dst d0: d0 src: src s0: s0 n: n [
    <lisp: ''copy-elements!''>
    <arg: #dst type: ''Oop''>
    <arg: #src type: ''Oop''>
    n > 0 ifTrue: [(self oopFmt: dst) = self fmtBytes ifTrue: [^Memory copyTo: (dst + 24) + d0 from: (src + 24) + s0 count: n]. Memory copyTo: (dst + 24) + (8 * d0) from: (src + 24) + (8 * s0) count: 8 * n. ((self oopFmt: dst) = self fmtPtr and: [dst < (Lisp at: ''nur-lo'')]) ifTrue: [Lisp call: ''remember-range!'' with: dst with: (dst + 24) + (8 * d0) with: 8 * n. ^Lisp call: ''gc-regray!'' with: dst]. ^0].
    ^0
  ]
  SysRtPrims class >> splitWords: s [
    <lisp: ''split-words''>
    | v b i |
    v := SysRtBase vecNew.
    b := SysRtBase sbNew.
    i := 0.
    [Memory u8At: s + i] whileTrue: [(Memory u8At: s + i) = 32 ifTrue: [(SysRtBase sbLen: b) > 0 ifTrue: [SysRtBase vecPush: v x: (SysRtBase strdup: (SysRtBase sbStr: b)). SysRtBase sbReset: b]] ifFalse: [SysRtBase sbPutc: b c: (Memory u8At: s + i)]. i := i + 1].
    (SysRtBase sbLen: b) > 0 ifTrue: [SysRtBase vecPush: v x: (SysRtBase strdup: (SysRtBase sbStr: b))].
    ^v
  ]
  SysRtPrims class >> isImm: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^o bitAnd: 3
  ]
  SysRtPrims class >> oopFmt: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(Memory at: o + 16) bitAnd: 3
  ]
  SysRtPrims class >> oopAt: o i: i [
    <inline>
    <arg: #o type: ''Oop''>
    <returns: ''Oop''>
    ^(Memory at: o + ((i + 3) * 8)) as: ''Oop''
  ]
  SysRtPrims class >> stBool: b [
    <inline>
    <returns: ''Oop''>
    ^b ifTrue: [Lisp at: ''st-true''] ifFalse: [Lisp at: ''st-false'']
  ]
  SysRtPrims class >> isPtr: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(o bitAnd: 3) not
  ]
  SysRtPrims class >> isInt: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^o bitAnd: 1
  ]
  SysRtPrims class >> oopByteAt: o i: i [
    <inline>
    <arg: #o type: ''Oop''>
    ^Memory u8At: (o + 24) + i
  ]
  SysRtPrims class >> ctxAtPut: o i: i v: v [
    <inline>
    <barrier>
    <arg: #o type: ''Oop''>
    <arg: #v type: ''Oop''>
    ^Memory at: o + ((i + 3) * 8) put: v
  ]
  SysRtPrims class >> max: a b: b [
    <inline>
    ^a > b ifTrue: [a] ifFalse: [b]
  ]
  SysRtPrims class >> intVal: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^o >> 1
  ]
  SysRtPrims class >> arg: argc i: i [
    <inline>
    <returns: ''Oop''>
    ^self oopAt: (Lisp at: ''ip-ctx'') i: (self argSlot: argc i: i)
  ]
  SysRtPrims class >> argSlot: argc i: i [
    <inline>
    ^(Lisp at: ''ip-sp'') - ((argc - i) + 1)
  ]
  SysRtPrims class >> push: v [
    <arg: #v type: ''Oop''>
    self ctxAtPut: (Lisp at: ''ip-ctx'') i: (Lisp at: ''ip-sp'') v: v.
    Lisp at: ''ip-sp'' put: (Lisp at: ''ip-sp'') + 1
  ]
  SysRtPrims class >> oopSize: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(Memory at: o + 16) >> 8
  ]
  SysRtPrims class >> min: a b: b [
    <inline>
    ^a < b ifTrue: [a] ifFalse: [b]
  ]
  SysRtPrims class >> isFloat: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(o bitAnd: 7) = 2
  ]
  SysRtPrims class >> oopClass: o [
    <inline>
    <arg: #o type: ''Oop''>
    <returns: ''Oop''>
    ^(o bitAnd: 3) = 0 ifTrue: [(Memory at: o) as: ''Oop''] ifFalse: [(o bitAnd: 1) = 1 ifTrue: [Lisp at: ''cls-smallint''] ifFalse: [Lisp at: ''cls-smallfloat'']]
  ]
  SysRtPrims class >> oopByteAtPut: o i: i v: v [
    <inline>
    <arg: #o type: ''Oop''>
    ^Memory u8At: (o + 24) + i put: v
  ]
  SysRtPrims class >> stInt: n [
    <inline>
    <returns: ''Oop''>
    ^((n << 1) bitOr: 1) as: ''Oop''
  ]
  SysRtPrims class >> primReturn: argc v: v [
    <inline>
    <arg: #v type: ''Oop''>
    Lisp at: ''ip-sp'' put: (Lisp at: ''ip-sp'') - (argc + 1).
    self push: v.
    ^1
  ]
  SysRtPrims class >> fmtBytes [ <constant> ^1 ]
  SysRtPrims class >> fmtWords [ <constant> ^2 ]
  SysRtPrims class >> fmtPtr [ <constant> ^0 ]
  SysRtPrims class >> runPrim2: n argc: argc [
    <lisp: ''run-prim2!''>
    | rcv o tb src s v name super2 c a bytes o2 c2 s2 e src2 ss cnt o3 t c0 r old a2 k i3 w3 v3 |
    rcv := self arg: argc i: 0.
    n caseOf: {[30] -> [(self isBytesObj: rcv) ifTrue: [^self primReturn: argc v: (self stInt: (self bytesHash: rcv))]. ^0]. [31] -> [o := self arg: argc i: 1. (Lisp call: ''proxy?'' with: o) ifTrue: [^0]. ^self primReturn: argc v: (self stBool: ((self isBytesObj: rcv) and: [(self isBytesObj: o) and: [self isBytesEqual: rcv b: o]]))]. [34] -> [(self isBytesObj: rcv) ifTrue: [Lisp call: ''gc-ensure!'' with: 64 + (self oopSize: rcv). tb := Lisp call: ''active-vat-symbols''. tb = 0 ifTrue: [^self primReturn: argc v: (Lisp call: ''st-symbol'' with: (self oopCstr: (self arg: argc i: 0)))]. Lisp call: ''gc-ensure!'' with: (Lisp call: ''vsym-room'' with: tb with: (self oopSize: (self arg: argc i: 0))). tb := Lisp call: ''active-vat-symbols''. ^self primReturn: argc v: (Lisp call: ''vsym-intern'' with: tb with: (self oopCstr: (self arg: argc i: 0)))]. ^0]. [35] -> [(self isBytesObj: rcv) ifTrue: [Lisp call: ''gc-ensure!'' with: 64 + (self oopSize: rcv). src := self arg: argc i: 0. s := Lisp call: ''new-sized'' with: (Lisp at: ''cls-string'') with: (self oopSize: src). self copyElements: s d0: 0 src: (self arg: argc i: 0) s0: 0 n: (self oopSize: (self arg: argc i: 0)). ^self primReturn: argc v: s]. ^0]. [52] -> [(self isBytesObj: (self arg: argc i: 1)) ifTrue: [Lisp call: ''st-put-str'' with: (self arg: argc i: 1). ^self primReturn: argc v: rcv]. ^0]. [60] -> [v := self arg: argc i: 1. ((self isInt: v) and: [((self intVal: v) >= 0) and: [(self intVal: v) < 1114112]]) ifTrue: [Lisp call: ''gc-ensure!'' with: 64. ^self primReturn: argc v: (Lisp call: ''st-char'' with: (self intVal: (self arg: argc i: 1)))]. ^0]. [71] -> [(self isClassObj: rcv) ifTrue: [^self primReturn: argc v: (Lisp call: ''class-super'' with: rcv)]. ^0]. [72] -> [(self isClassObj: rcv) ifTrue: [^self primReturn: argc v: (Lisp call: ''class-name'' with: rcv)]. ^0]. [73] -> [(self isClassObj: rcv) ifTrue: [^self primReturn: argc v: (self oopAt: rcv i: self clsThis)]. ^0]. [74] -> [((Lisp call: ''smirror-ok?'' with: argc with: 2 with: rcv) and: [(self isClassObj: rcv) and: [(self isBytesObj: (self arg: argc i: 1)) and: [((Lisp call: ''vf-inherits?'' with: rcv with: (Lisp at: ''cls-context'')) not) and: [((Lisp call: ''vf-inherits?'' with: rcv with: (Lisp call: ''process-class'')) not) and: [(((Lisp call: ''smirror-class'') ~= 0 and: [Lisp call: ''vf-inherits?'' with: rcv with: (Lisp call: ''smirror-class'')]) not) and: [(((Lisp call: ''vatsyms-class'') ~= 0 and: [Lisp call: ''vf-inherits?'' with: rcv with: (Lisp call: ''vatsyms-class'')]) not) and: [(((Lisp call: ''capa-class'') ~= 0 and: [Lisp call: ''vf-inherits?'' with: rcv with: (Lisp call: ''capa-class'')]) not) and: [((Lisp call: ''pcell-class'') ~= 0 and: [Lisp call: ''vf-inherits?'' with: rcv with: (Lisp call: ''pcell-class'')]) not]]]]]]]]) ifTrue: [Lisp call: ''gc-ensure!'' with: 4096. name := self oopCstr: (self arg: argc i: 1). super2 := self arg: argc i: 0. c := Lisp call: ''find-class'' with: name. (c ~= 0 and: [((Lisp call: ''class-super'' with: c) ~= super2) and: [Lisp call: ''shape-fixed?'' with: c]]) ifTrue: [^0]. (c = 0 or: [(Lisp call: ''class-super'' with: c) ~= super2]) ifTrue: [c := Lisp call: ''class-define!'' with: name with: super2]. ^self primReturn: argc v: c]. ^0]. [75] -> [((self isClassObj: rcv) and: [self isBytesObj: (self arg: argc i: 1)]) ifTrue: [^self primReturn: argc v: (self stBool: ((Lisp call: ''lookup'' with: rcv with: (self arg: argc i: 1)) as: ''Word''))]. ^0]. [77] -> [((Lisp call: ''smirror-ok?'' with: argc with: 2 with: rcv) and: [(self isClassObj: rcv) and: [self isBytesObj: (self arg: argc i: 1)]]) ifTrue: [Lisp call: ''gc-ensure!'' with: 4096. (Lisp call: ''class-add-ivars!'' with: (self arg: argc i: 0) with: (self splitWords: (self oopCstr: (self arg: argc i: 1)))) ifTrue: [^self primReturn: argc v: (self arg: argc i: 0)]. ^0]. ^0]. [80] -> [(self isBytesObj: (self arg: argc i: 1)) ifTrue: [Lisp call: ''gc-ensure!'' with: 4096. Lisp call: ''global-define!'' with: (self oopCstr: (self arg: argc i: 1)) with: (self arg: argc i: 2). ^self primReturn: argc v: (self arg: argc i: 2)]. ^0]. [81] -> [(self isBytesObj: (self arg: argc i: 1)) ifTrue: [a := Lisp call: ''global-find'' with: (self oopCstr: (self arg: argc i: 1)). a ifTrue: [^self primReturn: argc v: (self oopAt: a i: 1)]. ^0]. ^0]. [82] -> [(self isBytesObj: (self arg: argc i: 1)) ifTrue: [^self primReturn: argc v: (self stBool: ((Lisp call: ''global-find'' with: (self oopCstr: (self arg: argc i: 1))) as: ''Word''))]. ^0]. [90] -> [Lisp call: ''repl-color!'' with: ''31''. Lisp call: ''st-puts'' with: ''Error: ''. (self isBytesObj: (self arg: argc i: 1)) ifTrue: [Lisp call: ''st-put-str'' with: (self arg: argc i: 1)]. Lisp call: ''st-putc'' with: 10. Lisp call: ''st-backtrace''. Lisp call: ''repl-color!'' with: ''0''. (Lisp at: ''repl-mode'') ifTrue: [Lisp call: ''st-abort!'' with: 1. ^self primReturn: argc v: (Lisp at: ''st-nil'')]. ^Lisp call: ''st-fatal!'' with: 9]. [91] -> [Lisp call: ''repl-color!'' with: ''31''. Lisp call: ''st-puts'' with: ''doesNotUnderstand: ''. Lisp call: ''put-class-name!'' with: (self oopClass: rcv). Lisp call: ''st-puts'' with: ''>>''. Lisp call: ''st-put-str'' with: (self oopAt: (self arg: argc i: 1) i: 0). Lisp call: ''st-putc'' with: 10. Lisp call: ''st-backtrace''. Lisp call: ''repl-color!'' with: ''0''. (Lisp at: ''repl-mode'') ifTrue: [Lisp call: ''st-abort!'' with: 1. ^self primReturn: argc v: (Lisp at: ''st-nil'')]. ^Lisp call: ''st-fatal!'' with: 3]. [92] -> [Lisp call: ''st-backtrace''. ^self primReturn: argc v: rcv]. [95] -> [(self isImm: rcv) ifTrue: [^self primReturn: argc v: rcv]. (Lisp call: ''runtime-made?'' with: rcv) ifTrue: [^0]. bytes := 24 + (8 * (Lisp call: ''data-words'' with: (self oopFmt: rcv) with: (self oopSize: rcv))). bytes > ((Lisp at: ''sth-max'') - (Lisp at: ''sth-base'')) ifTrue: [^0]. (Lisp call: ''gc-ensure-bounded!'' with: bytes) = 0 ifTrue: [^0]. o2 := self arg: argc i: 0. c2 := Lisp call: ''oop-alloc'' with: (self oopClass: o2) with: (self oopFmt: o2) with: (self oopSize: o2). self copyElements: c2 d0: 0 src: (self arg: argc i: 0) s0: 0 n: (self oopSize: (self arg: argc i: 0)). ^self primReturn: argc v: c2]. [96] -> [s2 := self arg: argc i: 1. e := self arg: argc i: 2. src2 := self arg: argc i: 3. ss := self arg: argc i: 4. ((self isPtr: rcv) and: [(self isPtr: src2) and: [(self isInt: s2) and: [(self isInt: e) and: [(self isInt: ss) and: [((self isFrozen: rcv) not) and: [((self oopFmt: rcv) = (self oopFmt: src2)) and: [(self oopFmt: rcv) ~= self fmtWords]]]]]]]) ifTrue: [cnt := 1 + ((self intVal: e) - (self intVal: s2)). (cnt >= 0 and: [((self intVal: s2) >= 1) and: [((self intVal: ss) >= 1) and: [(((self intVal: e) - 0) <= ((self oopSize: rcv) - (self fixedOf: rcv))) and: [((self intVal: ss) + (cnt - 1)) <= ((self oopSize: src2) - (self fixedOf: src2))]]]]) ifTrue: [self barrier: rcv. self copyElements: rcv d0: (self fixedOf: rcv) + ((self intVal: s2) - 1) src: src2 s0: (self fixedOf: src2) + ((self intVal: ss) - 1) n: cnt. ^self primReturn: argc v: rcv]. ^0]. ^0]. [364] -> [i3 := self arg: argc i: 1. ((self isBytesObj: rcv) and: [(self isInt: i3) and: [((self intVal: i3) >= 1) and: [((self intVal: i3) + 7) <= (self oopSize: rcv)]]]) ifTrue: [w3 := Memory at: rcv + (23 + (self intVal: i3)). (w3 >= 0 and: [self isFitsInt: w3]) ifTrue: [^self primReturn: argc v: (self stInt: w3)]. ^0]. ^0]. [365] -> [i3 := self arg: argc i: 1. v3 := self arg: argc i: 2. ((self isBytesObj: rcv) and: [((self isFrozen: rcv) not) and: [(self isInt: i3) and: [(self isInt: v3) and: [((self intVal: v3) >= 0) and: [((self intVal: i3) >= 1) and: [((self intVal: i3) + 7) <= (self oopSize: rcv)]]]]]]) ifTrue: [self barrier: rcv. Memory at: rcv + (23 + (self intVal: i3)) put: (self intVal: v3). ^self primReturn: argc v: v3]. ^0]. [97] -> [o3 := argc = 1 ifTrue: [self arg: argc i: 1] ifFalse: [rcv]. (self isImm: o3) ifTrue: [^self primReturn: argc v: (self stInt: ((self isInt: o3) ifTrue: [self intVal: o3] ifFalse: [o3 >>> 3]))]. ^self primReturn: argc v: (self stInt: (Lisp call: ''oop-oid'' with: o3))]. [93] -> [Lisp call: ''gc-full!''. ^self primReturn: argc v: (self arg: argc i: 0)]. [349] -> [t := self arg: argc i: 1. c0 := Lisp call: ''gc-clock''. t = (Lisp at: ''st-nil'') ifTrue: [(Lisp at: ''gc-phase'') = 0 ifTrue: [Lisp at: ''gc-full-steps-time'' put: 0. Lisp call: ''gc-minor-inner!'' with: 2. Lisp call: ''gc-full-step-time!'' with: c0. ^self primReturn: argc v: (self stInt: -1)]. Lisp call: ''gc-full-step!''. ^self primReturn: argc v: (Lisp at: ''st-nil'')]. t = (self stInt: -3) ifTrue: [r := Lisp call: ''gc-alloc-retry!''. ^self primReturn: argc v: (r = 1 ifTrue: [(Lisp at: ''st-true'')] ifFalse: [r = 2 ifTrue: [self stInt: 2] ifFalse: [r = 0 ifTrue: [(Lisp at: ''st-false'')] ifFalse: [(Lisp at: ''st-nil'')]]])]. (t = (self stInt: -4) or: [(self isPtr: t) and: [(self oopClass: t) = (Lisp call: ''find-class'' with: ''Semaphore'')]]) ifTrue: [old := (Lisp at: ''low-space-sem''). Lisp at: ''low-space-sem'' put: (t = (self stInt: -4) ifTrue: [0] ifFalse: [t]). ^self primReturn: argc v: (old ifTrue: [old] ifFalse: [(Lisp at: ''st-nil'')])]. t = (self stInt: -5) ifTrue: [Lisp call: ''gc-pause-reset!''. ^self primReturn: argc v: (Lisp at: ''st-true'')]. t = (self stInt: -6) ifTrue: [Lisp call: ''gc-share!''. ^self primReturn: argc v: (Lisp at: ''st-true'')]. t = (self stInt: -2) ifTrue: [(Lisp at: ''gc-phase'') = 0 ifTrue: [^self primReturn: argc v: (Lisp at: ''st-true'')]. Lisp call: ''gc-full-step!''. ^self primReturn: argc v: (self stInt: -2)]. t = (self stInt: -1) ifTrue: [(Lisp at: ''gc-phase'') = 0 ifTrue: [Lisp call: ''gc-start-cycle!''. Lisp call: ''gc-full-step-time!'' with: c0. ^self primReturn: argc v: (self stInt: (Lisp at: ''gc-cycles''))]. Lisp call: ''gc-full-step!''. ^self primReturn: argc v: (Lisp at: ''st-nil'')]. (self isInt: t) not ifTrue: [^0]. ((Lisp at: ''gc-cycles'') > (self intVal: t) or: [(Lisp at: ''gc-phase'') = 0]) ifTrue: [Lisp at: ''gc-count'' put: (Lisp at: ''gc-count'') + 1. Lisp at: ''gc-t0'' put: (Lisp call: ''gc-clock'') - (Lisp at: ''gc-full-steps-time''). Lisp call: ''gc-note-time!'' with: ((Lisp at: ''sth-end'') - (Lisp at: ''sth-base'')) - (Lisp call: ''old-free-bytes''). Lisp call: ''gc-after!''. ^self primReturn: argc v: (Lisp at: ''st-true'')]. Lisp call: ''gc-full-step!''. Lisp call: ''gc-full-step-time!'' with: c0. ^self primReturn: argc v: (self arg: argc i: 1)]. [266] -> [Lisp call: ''gc-compact-old!''. ^self primReturn: argc v: (self arg: argc i: 0)]. [265] -> [Lisp call: ''gc-ensure!'' with: 512. a2 := Lisp call: ''array-new'' with: 33. self oopAtPut: a2 i: 32 v: (self stInt: (Lisp at: ''by-freed'')). k := 0. [k < self gcPauseKinds] whileTrue: [self oopAtPut: a2 i: 24 + k v: (self stInt: (Lisp call: ''gc-pause-max-at'' with: k)). k := k + 1]. self oopAtPut: a2 i: 31 v: (self stInt: (Lisp at: ''gc-rs-max'')). self oopAtPut: a2 i: 23 v: (self stInt: (Lisp call: ''low-space-spare'')). self oopAtPut: a2 i: 21 v: (self stInt: (Lisp at: ''low-space-pct'')). self oopAtPut: a2 i: 22 v: (self stInt: (Lisp at: ''low-space-level'')). self oopAtPut: a2 i: 17 v: (self stInt: (Lisp at: ''gc-work-total'')). self oopAtPut: a2 i: 18 v: (self stInt: (Lisp at: ''gc-freed-last'')). self oopAtPut: a2 i: 19 v: (self stInt: (Lisp at: ''sth-max'') - (Lisp at: ''sth-base'')). self oopAtPut: a2 i: 20 v: (self stInt: (Lisp at: ''gc-grows'')). self oopAtPut: a2 i: 15 v: (self stInt: (Lisp at: ''gc-compactions'')). self oopAtPut: a2 i: 16 v: (self stInt: (self max: (Lisp call: ''fl-largest'') b: (Lisp at: ''om-limit'') - (Lisp at: ''om-free''))). self oopAtPut: a2 i: 13 v: (self stInt: (Lisp at: ''gc-cycles'')). self oopAtPut: a2 i: 14 v: (self stInt: (Lisp at: ''gc-remark-max'')). self oopAtPut: a2 i: 8 v: (self stInt: (Lisp at: ''gc-minor-count'')). self oopAtPut: a2 i: 9 v: (self stInt: (Lisp at: ''gc-minor-total'')). self oopAtPut: a2 i: 10 v: (self stInt: (Lisp at: ''gc-minor-max'')). self oopAtPut: a2 i: 11 v: (self stInt: (Lisp at: ''gc-promoted-total'')). self oopAtPut: a2 i: 12 v: (self stInt: (Lisp at: ''eden-end'') - (Lisp at: ''eden-base'')). self oopAtPut: a2 i: 0 v: (self stInt: (Lisp at: ''gc-count'')). self oopAtPut: a2 i: 1 v: (self stInt: (Lisp at: ''gc-time-total'')). self oopAtPut: a2 i: 2 v: (self stInt: (Lisp at: ''gc-time-max'')). self oopAtPut: a2 i: 3 v: (self stInt: (Lisp at: ''gc-time-last'')). self oopAtPut: a2 i: 4 v: (self stInt: (Lisp at: ''gc-bytes-total'')). self oopAtPut: a2 i: 5 v: (self stInt: (Lisp at: ''gc-live-last'')). self oopAtPut: a2 i: 6 v: (self stInt: (Lisp at: ''sth-end'') - (Lisp at: ''sth-base'')). self oopAtPut: a2 i: 7 v: (self stInt: (Lisp call: ''gc-free-bytes'')). ^self primReturn: argc v: a2]} otherwise: [^(Lisp at: ''prim-unknown'')]
  ]
  SysRtPrims class >> isFrozen: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(self isPtr: o) and: [(Memory at: o + 16) bitAnd: 8]
  ]
  SysRtPrims class >> barrier: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^((Memory at: o + 16) bitAnd: 72) ifTrue: [Lisp call: ''barrier-hit!'' with: o] ifFalse: [0]
  ]
  SysRtPrims class >> oopAtPut: o i: i v: v [
    <inline>
    <barrier>
    <arg: #o type: ''Oop''>
    <arg: #v type: ''Oop''>
    | p |
    p := o + (24 + (8 * i)).
    Memory at: p put: v.
    ^Lisp call: ''wb-at!'' with: o with: p with: v
  ]
  SysRtPrims class >> clsThis [ <constant> ^5 ]
  SysRtPrims class >> gcPauseKinds [ <constant> ^7 ]

]' ]
  "48-screen.lisp : écran texte (cellules, texte, remplissage, lignes, coloration) ; screen-text!, screen-lines!, screen-render! et run-prim5! ajoutées à l''étape 10b (#310)"
  SysRuntime class >> screenSource [ ^'SysModule subclass: SysRtScreen [
  SysRtScreen class >> isPtrArray: o [
    <lisp: ''ptr-array?''>
    <arg: #o type: ''Oop''>
    ^(self isPtr: o) and: [(self oopFmt: o) = self fmtPtr]
  ]
  SysRtScreen class >> isRectOk: r [
    <lisp: ''rect-ok?''>
    <arg: #r type: ''Oop''>
    ^(self isPtrArray: r) and: [((self oopSize: r) >= 4) and: [(self isInt: (self oopAt: r i: 0)) and: [(self isInt: (self oopAt: r i: 1)) and: [(self isInt: (self oopAt: r i: 2)) and: [self isInt: (self oopAt: r i: 3)]]]]]
  ]
  SysRtScreen class >> isScreenOk: s [
    <lisp: ''screen-ok?''>
    <arg: #s type: ''Oop''>
    ^(self isPtrArray: s) and: [((self oopSize: s) >= 8) and: [(self isInt: (self oopAt: s i: self scrWidth)) and: [(self isInt: (self oopAt: s i: self scrHeight)) and: [(self isPtrArray: (self oopAt: s i: self scrCells)) and: [(self isPtrArray: (self oopAt: s i: self scrOld)) and: [((self oopSize: (self oopAt: s i: self scrCells)) = ((self intVal: (self oopAt: s i: self scrWidth)) * (self intVal: (self oopAt: s i: self scrHeight)))) and: [(self oopSize: (self oopAt: s i: self scrOld)) = (self oopSize: (self oopAt: s i: self scrCells))]]]]]]]
  ]
  SysRtScreen class >> sbUtf8: b c: c [
    <lisp: ''sb-utf8!''>
    c < 128 ifTrue: [^SysRtBase sbPutc: b c: c].
    c < 2048 ifTrue: [SysRtBase sbPutc: b c: 192 + (c >> 6). ^SysRtBase sbPutc: b c: 128 + (c bitAnd: 63)].
    c < 65536 ifTrue: [SysRtBase sbPutc: b c: 224 + (c >> 12). SysRtBase sbPutc: b c: 128 + ((c >> 6) bitAnd: 63). ^SysRtBase sbPutc: b c: 128 + (c bitAnd: 63)].
    SysRtBase sbPutc: b c: 240 + (c >> 18).
    SysRtBase sbPutc: b c: 128 + ((c >> 12) bitAnd: 63).
    SysRtBase sbPutc: b c: 128 + ((c >> 6) bitAnd: 63).
    ^SysRtBase sbPutc: b c: 128 + (c bitAnd: 63)
  ]
  SysRtScreen class >> screenSafeCp: c [
    <lisp: ''screen-safe-cp''>
    (c < 32 or: [(c = 127) or: [(c >= 128 and: [c < 160]) or: [(c >= 55296 and: [c < 57344]) or: [c > 1114111]]]]) ifTrue: [^65533].
    ^c
  ]
  SysRtScreen class >> sbSgr: b a: a [
    <lisp: ''sb-sgr!''>
    | st f bg |
    st := a >> 18.
    f := (a bitAnd: 511) - 1.
    bg := ((a >> 9) bitAnd: 511) - 1.
    SysRtBase sbPutc: b c: 27.
    SysRtBase sbPuts: b s: ''[0''.
    (st bitAnd: 1) ifTrue: [SysRtBase sbPuts: b s: '';1''].
    (st bitAnd: 2) ifTrue: [SysRtBase sbPuts: b s: '';2''].
    (st bitAnd: 16) ifTrue: [SysRtBase sbPuts: b s: '';3''].
    (st bitAnd: 4) ifTrue: [SysRtBase sbPuts: b s: '';4''].
    (st bitAnd: 8) ifTrue: [SysRtBase sbPuts: b s: '';7''].
    f >= 0 ifTrue: [f < 8 ifTrue: [SysRtBase sbPutc: b c: 59. SysRtBase sbInt: b n: 30 + f] ifFalse: [SysRtBase sbPuts: b s: '';38;5;''. SysRtBase sbInt: b n: f]].
    bg >= 0 ifTrue: [bg < 8 ifTrue: [SysRtBase sbPutc: b c: 59. SysRtBase sbInt: b n: 40 + bg] ifFalse: [SysRtBase sbPuts: b s: '';48;5;''. SysRtBase sbInt: b n: bg]].
    ^SysRtBase sbPutc: b c: 109
  ]
  SysRtScreen class >> sbMove: b x: x y: y [
    <lisp: ''sb-move!''>
    SysRtBase sbPutc: b c: 27.
    SysRtBase sbPutc: b c: 91.
    SysRtBase sbInt: b n: y + 1.
    SysRtBase sbPutc: b c: 59.
    SysRtBase sbInt: b n: x + 1.
    ^SysRtBase sbPutc: b c: 72
  ]
  SysRtScreen class >> scrPut: cells row: row cx: cx cl: cl cr: cr c: c hi: hi [
    <lisp: ''scr-put!''>
    <arg: #cells type: ''Oop''>
    (cx >= cl and: [cx < cr]) ifTrue: [^Lisp call: ''oop-at-put!'' with: cells with: row + cx with: (self stInt: (c = 0 ifTrue: [65533] ifFalse: [c]) + hi)].
    ^0
  ]
  SysRtScreen class >> screenBlit: dst src: src x: x y: y r: r [
    <lisp: ''screen-blit!''>
    <arg: #src type: ''Oop''>
    <arg: #r type: ''Oop''>
    <arg: #dst type: ''Oop''>
    | w h sw sh dc sc l t rr bb row |
    w := self intVal: (self oopAt: dst i: self scrWidth).
    h := self intVal: (self oopAt: dst i: self scrHeight).
    sw := self intVal: (self oopAt: src i: self scrWidth).
    sh := self intVal: (self oopAt: src i: self scrHeight).
    dc := self oopAt: dst i: self scrCells.
    sc := self oopAt: src i: self scrCells.
    l := self max: 0 b: (self max: x b: (self intVal: (self oopAt: r i: 0))).
    t := self max: 0 b: (self max: y b: (self intVal: (self oopAt: r i: 1))).
    rr := self min: w b: (self min: x + sw b: (self intVal: (self oopAt: r i: 0)) + (self intVal: (self oopAt: r i: 2))).
    bb := self min: h b: (self min: y + sh b: (self intVal: (self oopAt: r i: 1)) + (self intVal: (self oopAt: r i: 3))).
    l < rr ifTrue: [row := t. [row < bb] whileTrue: [Memory copyTo: (dc + 24) + (8 * ((row * w) + l)) from: (sc + 24) + (8 * (((row - y) * sw) + (l - x))) count: 8 * (rr - l). row := row + 1]. ^0].
    ^0
  ]
  SysRtScreen class >> screenFill: scr r: r v: v [
    <lisp: ''screen-fill!''>
    <arg: #scr type: ''Oop''>
    <arg: #r type: ''Oop''>
    | w h cells sv l t rr bb y p end |
    w := self intVal: (self oopAt: scr i: self scrWidth).
    h := self intVal: (self oopAt: scr i: self scrHeight).
    cells := self oopAt: scr i: self scrCells.
    sv := self stInt: v.
    l := self max: 0 b: (self intVal: (self oopAt: r i: 0)).
    t := self max: 0 b: (self intVal: (self oopAt: r i: 1)).
    rr := self min: w b: (self intVal: (self oopAt: r i: 0)) + (self intVal: (self oopAt: r i: 2)).
    bb := self min: h b: (self intVal: (self oopAt: r i: 1)) + (self intVal: (self oopAt: r i: 3)).
    y := t.
    [y < bb] whileTrue: [p := (cells + 24) + (8 * ((y * w) + l)). end := (cells + 24) + (8 * ((y * w) + rr)). [p < end] whileTrue: [Memory at: p put: (sv as: ''Word''). p := p + 8]. y := y + 1]
  ]
  SysRtScreen class >> scrCode: v [
    <lisp: ''scr-code''>
    <arg: #v type: ''Oop''>
    ^(v >> 1) bitAnd: 16777215
  ]
  SysRtScreen class >> isScrWide: code [
    <lisp: ''scr-wide?''>
    ^code >= 4352 and: [(Lisp call: ''cp-width'' with: code) = 2]
  ]
  SysRtScreen class >> scrEmit: b cells: cells old: old i: i x: x w: w [
    <lisp: ''scr-emit!''>
    <arg: #cells type: ''Oop''>
    <arg: #old type: ''Oop''>
    | v code a wide |
    v := self oopAt: cells i: i.
    code := self scrCode: v.
    a := (v >> 1) >> 24.
    wide := self isScrWide: code.
    a ~= (Lisp at: ''scr-cur'') ifTrue: [Lisp at: ''scr-cur'' put: a. self sbSgr: b a: a].
    (wide and: [((x + 1) < w) and: [(self scrCode: (self oopAt: cells i: i + 1)) = self scrCont]]) ifTrue: [self sbUtf8: b c: (self screenSafeCp: code). Lisp call: ''oop-at-put!'' with: old with: i with: v. Lisp call: ''oop-at-put!'' with: old with: i + 1 with: (self oopAt: cells i: i + 1). ^2].
    (wide or: [(code = self scrCont) or: [code >= 768 and: [(Lisp call: ''cp-width'' with: code) = 0]]]) ifTrue: [SysRtBase sbPutc: b c: 32. Lisp call: ''oop-at-put!'' with: old with: i with: v. ^1].
    self sbUtf8: b c: (self screenSafeCp: code).
    Lisp call: ''oop-at-put!'' with: old with: i with: v.
    ^1
  ]
  SysRtScreen class >> hlAt: s j: j [
    <lisp: ''hl-at''>
    <arg: #s type: ''Oop''>
    ^self oopByteAt: s i: j - 1
  ]
  SysRtScreen class >> isHlLetter: b [
    <lisp: ''hl-letter?''>
    ^(b >= 97 and: [b <= 122]) or: [(b >= 65 and: [b <= 90]) or: [b = 95]]
  ]
  SysRtScreen class >> isHlDigit: b [
    <lisp: ''hl-digit?''>
    ^b >= 48 and: [b <= 57]
  ]
  SysRtScreen class >> isHlWord: b [
    <lisp: ''hl-word?''>
    ^(self isHlLetter: b) or: [self isHlDigit: b]
  ]
  SysRtScreen class >> hlCloseString: s i: i [
    <lisp: ''hl-close-string''>
    <arg: #s type: ''Oop''>
    | n j r |
    n := self oopSize: s.
    j := i + 1.
    r := 0.
    [r = 0 and: [j <= n]] whileTrue: [(self hlAt: s j: j) = 39 ifTrue: [(j < n and: [(self hlAt: s j: j + 1) = 39]) ifTrue: [j := j + 2] ifFalse: [r := j]] ifFalse: [j := j + 1]].
    ^r
  ]
  SysRtScreen class >> hlCloseComment: s i: i [
    <lisp: ''hl-close-comment''>
    <arg: #s type: ''Oop''>
    | n j r |
    n := self oopSize: s.
    j := i + 1.
    r := 0.
    [r = 0 and: [j <= n]] whileTrue: [(self hlAt: s j: j) = 34 ifTrue: [r := j] ifFalse: [j := j + 1]].
    ^r
  ]
  SysRtScreen class >> hlWordEnd: s i: i [
    <lisp: ''hl-word-end''>
    <arg: #s type: ''Oop''>
    | n j |
    n := self oopSize: s.
    j := i.
    [j < n and: [self isHlWord: (self hlAt: s j: j + 1)]] whileTrue: [j := j + 1].
    ^j
  ]
  SysRtScreen class >> hlNumberEnd: s i: i [
    <lisp: ''hl-number-end''>
    <arg: #s type: ''Oop''>
    | n j go b |
    n := self oopSize: s.
    j := i.
    go := 1.
    [go and: [j < n]] whileTrue: [b := self hlAt: s j: j + 1. (self isHlWord: b) ifTrue: [j := j + 1] ifFalse: [(b = 46 and: [((j + 1) < n) and: [self isHlDigit: (self hlAt: s j: j + 2)]]) ifTrue: [j := j + 1] ifFalse: [(b = 45 and: [((self hlAt: s j: j) = 101) and: [((j + 1) < n) and: [self isHlDigit: (self hlAt: s j: j + 2)]]]) ifTrue: [j := j + 1] ifFalse: [go := 0]]]].
    ^j
  ]
  SysRtScreen class >> isHlSame: s i: i j: j w: w [
    <lisp: ''hl-same?''>
    <arg: #s type: ''Oop''>
    | k ok |
    ^((j - i) + 1) = (SysRtBase strlen: w) and: [k := 0. ok := 1. [ok and: [(i + k) <= j]] whileTrue: [(self hlAt: s j: i + k) ~= (Memory u8At: w + k) ifTrue: [ok := 0]. k := k + 1]. ok]
  ]
  SysRtScreen class >> isHlPseudo: s i: i j: j [
    <lisp: ''hl-pseudo?''>
    <arg: #s type: ''Oop''>
    ^(self isHlSame: s i: i j: j w: ''self'') or: [(self isHlSame: s i: i j: j w: ''super'') or: [(self isHlSame: s i: i j: j w: ''nil'') or: [(self isHlSame: s i: i j: j w: ''true'') or: [(self isHlSame: s i: i j: j w: ''false'') or: [self isHlSame: s i: i j: j w: ''thisContext'']]]]]
  ]
  SysRtScreen class >> hlEmit: i j: j k: k [
    <lisp: ''hl-emit!''>
    SysRtBase vecPush: (Lisp at: ''hl-out'') x: i.
    SysRtBase vecPush: (Lisp at: ''hl-out'') x: j.
    ^SysRtBase vecPush: (Lisp at: ''hl-out'') x: k
  ]
  SysRtScreen class >> hlScan: s state: state [
    <lisp: ''hl-scan!''>
    <arg: #s type: ''Oop''>
    | n i out stop c k b j k2 c2 c3 c4 c5 |
    (Lisp at: ''hl-out'') = 0 ifTrue: [Lisp at: ''hl-out'' put: (SysRtBase vecNew)].
    Memory at: (Lisp at: ''hl-out'') + 8 put: 0.
    n := self oopSize: s.
    i := 1.
    out := 0.
    stop := 0.
    state > 0 ifTrue: [c := state = 1 ifTrue: [self hlCloseComment: s i: 0] ifFalse: [self hlCloseString: s i: 0]. k := state = 1 ifTrue: [2] ifFalse: [1]. c = 0 ifTrue: [n > 0 ifTrue: [self hlEmit: 1 j: n k: k]. out := state. stop := 1] ifFalse: [self hlEmit: 1 j: c k: k. i := c + 1]].
    [stop not and: [i <= n]] whileTrue: [b := self hlAt: s j: i. j := i. k2 := 0. b = 39 ifTrue: [c2 := self hlCloseString: s i: i. c2 = 0 ifTrue: [j := n. out := 2] ifFalse: [j := c2]. k2 := 1] ifFalse: [b = 34 ifTrue: [c3 := self hlCloseComment: s i: i. c3 = 0 ifTrue: [j := n. out := 1] ifFalse: [j := c3]. k2 := 2] ifFalse: [b = 36 ifTrue: [j := i + 1. [j < n and: [c4 := self hlAt: s j: j + 1. c4 >= 128 and: [c4 < 192]]] whileTrue: [j := j + 1]. j > n ifTrue: [j := n]. k2 := 3] ifFalse: [b = 35 ifTrue: [[j < n and: [c5 := self hlAt: s j: j + 1. (self isHlWord: c5) or: [c5 = 58]]] whileTrue: [j := j + 1]. k2 := 4] ifFalse: [(self isHlDigit: b) ifTrue: [j := self hlNumberEnd: s i: i. k2 := 5] ifFalse: [(self isHlLetter: b) ifTrue: [j := self hlWordEnd: s i: i. (j < n and: [((self hlAt: s j: j + 1) = 58) and: [(j + 1) = n or: [(self hlAt: s j: j + 2) ~= 61]]]) ifTrue: [j := j + 1. k2 := 6] ifFalse: [(self isHlPseudo: s i: i j: j) ifTrue: [k2 := 7] ifFalse: [(b >= 65 and: [b <= 90]) ifTrue: [k2 := 8]]]] ifFalse: [b = 94 ifTrue: [k2 := 9] ifFalse: [(b = 61 and: [((i + 1) < n) and: [((self hlAt: s j: i + 1) = 61) and: [(self hlAt: s j: i + 2) = 62]]]) ifTrue: [j := i + 2. k2 := 9] ifFalse: [(b = 58 and: [(i < n) and: [(self hlAt: s j: i + 1) = 61]]) ifTrue: [j := i + 1. k2 := 9] ifFalse: [b = 10 ifTrue: [k2 := 10]]]]]]]]]]. k2 > 0 ifTrue: [self hlEmit: i j: j k: k2]. i := j + 1].
    ^out
  ]
  SysRtScreen class >> screenRecolor: scr sp: sp line: line attrs: attrs x: x y: y skip: skip w: w r: r [
    <lisp: ''screen-recolor!''>
    <arg: #sp type: ''Oop''>
    <arg: #scr type: ''Oop''>
    <arg: #r type: ''Oop''>
    <arg: #line type: ''Oop''>
    <arg: #attrs type: ''Oop''>
    | sw sh cells rx ry n k pos col len rx2 i j kind att a c cp c2 cp2 c3 e hi px idx |
    sw := self intVal: (self oopAt: scr i: self scrWidth).
    sh := self intVal: (self oopAt: scr i: self scrHeight).
    cells := self oopAt: scr i: self scrCells.
    rx := self intVal: (self oopAt: r i: 0).
    ry := self intVal: (self oopAt: r i: 1).
    n := self oopSize: sp.
    k := 1.
    pos := 0.
    col := 0.
    len := self oopSize: line.
    rx2 := self min: sw b: rx + (self intVal: (self oopAt: r i: 2)).
    (y >= ry and: [(y < (ry + (self intVal: (self oopAt: r i: 3)))) and: [(y >= 0) and: [y < sh]]]) ifTrue: [[(k + 2) < n] whileTrue: [i := self oopAt: sp i: k. j := self oopAt: sp i: k + 1. kind := self oopAt: sp i: k + 2. ((self isInt: i) and: [(self isInt: j) and: [(self isInt: kind) and: [((self intVal: kind) >= 1) and: [((self intVal: kind) <= (self oopSize: attrs)) and: [((self intVal: i) >= 1) and: [((self intVal: j) <= len) and: [((self intVal: i) - 1) >= pos]]]]]]]) ifTrue: [att := self oopAt: attrs i: (self intVal: kind) - 1. a := 0. [pos < ((self intVal: i) - 1)] whileTrue: [c := self oopByteAt: line i: pos. c < 128 ifTrue: [col := col + 1. pos := pos + 1] ifFalse: [cp := Lisp call: ''u8-decode'' with: line with: pos. col := col + (Lisp call: ''cp-width'' with: cp). pos := (Lisp at: ''u8-next'')]]. a := col. [pos < (self intVal: j)] whileTrue: [c2 := self oopByteAt: line i: pos. c2 < 128 ifTrue: [col := col + 1. pos := pos + 1] ifFalse: [cp2 := Lisp call: ''u8-decode'' with: line with: pos. col := col + (Lisp call: ''cp-width'' with: cp2). pos := (Lisp at: ''u8-next'')]]. ((self isInt: att) and: [((self intVal: att) >= 0) and: [(self intVal: att) < 1073741824]]) ifTrue: [c3 := self max: a b: skip. e := self min: col b: skip + w. hi := (self intVal: att) * 16777216. [c3 < e] whileTrue: [px := x + (c3 - skip). (px >= rx and: [(px >= 0) and: [px < rx2]]) ifTrue: [idx := (y * sw) + px. Lisp call: ''oop-at-put!'' with: cells with: idx with: (self stInt: ((self intVal: (self oopAt: cells i: idx)) bitAnd: 16777215) + hi)]. c3 := c3 + 1]]]. k := k + 3]. ^0].
    ^0
  ]
  SysRtScreen class >> isImm: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^o bitAnd: 3
  ]
  SysRtScreen class >> oopFmt: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(Memory at: o + 16) bitAnd: 3
  ]
  SysRtScreen class >> oopAt: o i: i [
    <inline>
    <arg: #o type: ''Oop''>
    <returns: ''Oop''>
    ^(Memory at: o + ((i + 3) * 8)) as: ''Oop''
  ]
  SysRtScreen class >> stBool: b [
    <inline>
    <returns: ''Oop''>
    ^b ifTrue: [Lisp at: ''st-true''] ifFalse: [Lisp at: ''st-false'']
  ]
  SysRtScreen class >> isPtr: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(o bitAnd: 3) not
  ]
  SysRtScreen class >> isInt: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^o bitAnd: 1
  ]
  SysRtScreen class >> oopByteAt: o i: i [
    <inline>
    <arg: #o type: ''Oop''>
    ^Memory u8At: (o + 24) + i
  ]
  SysRtScreen class >> ctxAtPut: o i: i v: v [
    <inline>
    <barrier>
    <arg: #o type: ''Oop''>
    <arg: #v type: ''Oop''>
    ^Memory at: o + ((i + 3) * 8) put: v
  ]
  SysRtScreen class >> max: a b: b [
    <inline>
    ^a > b ifTrue: [a] ifFalse: [b]
  ]
  SysRtScreen class >> intVal: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^o >> 1
  ]
  SysRtScreen class >> arg: argc i: i [
    <inline>
    <returns: ''Oop''>
    ^self oopAt: (Lisp at: ''ip-ctx'') i: (self argSlot: argc i: i)
  ]
  SysRtScreen class >> argSlot: argc i: i [
    <inline>
    ^(Lisp at: ''ip-sp'') - ((argc - i) + 1)
  ]
  SysRtScreen class >> push: v [
    <arg: #v type: ''Oop''>
    self ctxAtPut: (Lisp at: ''ip-ctx'') i: (Lisp at: ''ip-sp'') v: v.
    Lisp at: ''ip-sp'' put: (Lisp at: ''ip-sp'') + 1
  ]
  SysRtScreen class >> oopSize: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(Memory at: o + 16) >> 8
  ]
  SysRtScreen class >> min: a b: b [
    <inline>
    ^a < b ifTrue: [a] ifFalse: [b]
  ]
  SysRtScreen class >> isFloat: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(o bitAnd: 7) = 2
  ]
  SysRtScreen class >> oopClass: o [
    <inline>
    <arg: #o type: ''Oop''>
    <returns: ''Oop''>
    ^(o bitAnd: 3) = 0 ifTrue: [(Memory at: o) as: ''Oop''] ifFalse: [(o bitAnd: 1) = 1 ifTrue: [Lisp at: ''cls-smallint''] ifFalse: [Lisp at: ''cls-smallfloat'']]
  ]
  SysRtScreen class >> oopByteAtPut: o i: i v: v [
    <inline>
    <arg: #o type: ''Oop''>
    ^Memory u8At: (o + 24) + i put: v
  ]
  SysRtScreen class >> stInt: n [
    <inline>
    <returns: ''Oop''>
    ^((n << 1) bitOr: 1) as: ''Oop''
  ]
  SysRtScreen class >> primReturn: argc v: v [
    <inline>
    <arg: #v type: ''Oop''>
    Lisp at: ''ip-sp'' put: (Lisp at: ''ip-sp'') - (argc + 1).
    self push: v.
    ^1
  ]
  SysRtScreen class >> scrCells [ <constant> ^2 ]
  SysRtScreen class >> scrOld [ <constant> ^3 ]
  SysRtScreen class >> scrCont [ <constant> ^0 ]
  SysRtScreen class >> scrHeight [ <constant> ^1 ]
  SysRtScreen class >> scrWidth [ <constant> ^0 ]
  SysRtScreen class >> fmtPtr [ <constant> ^0 ]
  SysRtScreen class >> screenText: scr s: s x: x y: y a: a r: r mw: mw pad: pad [
    <lisp: ''screen-text!''>
    <arg: #scr type: ''Oop''>
    <arg: #s type: ''Oop''>
    <arg: #r type: ''Oop''>
    ^self screenTextSkip: scr s: s x: x y: y a: a r: r mw: mw pad: pad skip: 0 ell: 1
  ]
  SysRtScreen class >> screenTextSkip: scr s: s x: x y: y a: a r: r mw: mw pad: pad skip: skip ell: ell [
    <lisp: ''screen-text-skip!''>
    <arg: #scr type: ''Oop''>
    <arg: #s type: ''Oop''>
    <arg: #r type: ''Oop''>
    | w h cells len total i col k lead b cp n cl ct limit hi cr cb tl row b2 cp2 cw cx |
    w := self intVal: (self oopAt: scr i: self scrWidth).
    h := self intVal: (self oopAt: scr i: self scrHeight).
    cells := self oopAt: scr i: self scrCells.
    len := self oopSize: s.
    total := Lisp call: ''u8-width-upto'' with: s with: (self oopSize: s).
    i := 0.
    col := 0.
    k := 0.
    lead := 0.
    [i < len and: [col < skip]] whileTrue: [b := self oopByteAt: s i: i. b < 128 ifTrue: [i := i + 1. col := col + 1] ifFalse: [cp := Lisp call: ''u8-decode'' with: s with: i. i := (Lisp at: ''u8-next''). col := col + (Lisp call: ''cp-width'' with: cp)]].
    col > skip ifTrue: [lead := col - skip].
    n := self max: 0 b: total - skip.
    cl := self max: 0 b: (self intVal: (self oopAt: r i: 0)).
    ct := self max: 0 b: (self intVal: (self oopAt: r i: 1)).
    limit := mw < 0 ifTrue: [n] ifFalse: [pad ifTrue: [mw] ifFalse: [self min: n b: mw]].
    hi := a * 16777216.
    cr := self min: w b: (self intVal: (self oopAt: r i: 0)) + (self intVal: (self oopAt: r i: 2)).
    cb := self min: h b: (self intVal: (self oopAt: r i: 1)) + (self intVal: (self oopAt: r i: 3)).
    tl := (ell and: [(mw >= 1) and: [n > mw]]) ifTrue: [mw - 1] ifFalse: [limit].
    row := y * w.
    (y >= ct and: [y < cb]) ifTrue: [[k < lead and: [k < tl]] whileTrue: [self scrPut: cells row: row cx: x + k cl: cl cr: cr c: 32 hi: hi. k := k + 1]. [k < tl] whileTrue: [i >= len ifTrue: [self scrPut: cells row: row cx: x + k cl: cl cr: cr c: 32 hi: hi. k := k + 1] ifFalse: [b2 := self oopByteAt: s i: i. b2 < 128 ifTrue: [i := i + 1. self scrPut: cells row: row cx: x + k cl: cl cr: cr c: b2 hi: hi. k := k + 1] ifFalse: [cp2 := Lisp call: ''u8-decode'' with: s with: i. i := (Lisp at: ''u8-next''). cw := Lisp call: ''cp-width'' with: cp2. cx := x + k. cw = 0 ifTrue: [0] ifFalse: [cw = 1 ifTrue: [self scrPut: cells row: row cx: cx cl: cl cr: cr c: cp2 hi: hi. k := k + 1] ifFalse: [((k + 1) < tl and: [(cx >= cl) and: [(cx + 1) < cr]]) ifTrue: [self scrPut: cells row: row cx: cx cl: cl cr: cr c: cp2 hi: hi. self oopAtPut: cells i: (row + cx) + 1 v: (self stInt: self scrCont + hi). k := k + 2] ifFalse: [(k + 1) < tl ifTrue: [self scrPut: cells row: row cx: cx cl: cl cr: cr c: 32 hi: hi. self scrPut: cells row: row cx: cx + 1 cl: cl cr: cr c: 32 hi: hi. k := k + 2] ifFalse: [self scrPut: cells row: row cx: cx cl: cl cr: cr c: 32 hi: hi. k := k + 1]]]]]]]. tl < limit ifTrue: [self scrPut: cells row: row cx: x + tl cl: cl cr: cr c: 8230 hi: hi]].
    ^x + limit
  ]
  SysRtScreen class >> screenRender: scr [
    <lisp: ''screen-render!''>
    <arg: #scr type: ''Oop''>
    | b w h cells old atx aty count pc po i n v x y nc oc j end k |
    (Lisp at: ''scr-sb'') = 0 ifTrue: [Lisp at: ''scr-sb'' put: (SysRtBase sbNew)].
    SysRtBase sbReset: (Lisp at: ''scr-sb'').
    b := (Lisp at: ''scr-sb'').
    w := self intVal: (self oopAt: scr i: self scrWidth).
    h := self intVal: (self oopAt: scr i: self scrHeight).
    cells := self oopAt: scr i: self scrCells.
    old := self oopAt: scr i: self scrOld.
    atx := -1.
    aty := -1.
    count := 0.
    Lisp at: ''scr-cur'' put: -1.
    SysRtBase sbPutc: b c: 27.
    SysRtBase sbPuts: b s: ''[?25l''.
    pc := cells + 24.
    po := old + 24.
    i := 0.
    n := w * h.
    [i < n] whileTrue: [v := Memory at: pc. v ~= (Memory at: po) ifTrue: [x := i rem: w. y := i quo: w. nc := self scrCode: (v as: ''Oop''). oc := self scrCode: ((Memory at: po) as: ''Oop''). (nc = self scrCont or: [(oc = self scrCont) or: [(self isScrWide: nc) or: [self isScrWide: oc]]]) ifTrue: [j := (x > 0 and: [nc = self scrCont or: [oc = self scrCont]]) ifTrue: [i - 1] ifFalse: [i]. end := (y * w) + w. self sbMove: b x: (j rem: w) y: y. [j < end] whileTrue: [k := self scrEmit: b cells: cells old: old i: j x: (j rem: w) w: w. count := count + k. j := j + k]. atx := -1. pc := (cells + 24) + (8 * (end - 1)). po := (old + 24) + (8 * (end - 1)). i := end - 1] ifFalse: [(atx = x and: [aty = y]) not ifTrue: [self sbMove: b x: x y: y]. ((v >> 1) >> 24) ~= (Lisp at: ''scr-cur'') ifTrue: [Lisp at: ''scr-cur'' put: (v >> 1) >> 24. self sbSgr: b a: (Lisp at: ''scr-cur'')]. self sbUtf8: b c: (self screenSafeCp: nc). Memory at: po put: v. count := count + 1. atx := x + 1. aty := y]]. pc := pc + 8. po := po + 8. i := i + 1].
    (Lisp at: ''scr-cur'') ~= -1 ifTrue: [SysRtBase sbPutc: b c: 27. SysRtBase sbPuts: b s: ''[0m''].
    (self oopAt: scr i: self scrCon) = (Lisp at: ''st-true'') ifTrue: [self sbMove: b x: (self intVal: (self oopAt: scr i: self scrCx)) y: (self intVal: (self oopAt: scr i: self scrCy)). SysRtBase sbPutc: b c: 27. SysRtBase sbPuts: b s: ''[?25h''].
    ^count
  ]
  SysRtScreen class >> screenLines: scr arr: arr first: first x: x y: y w: w h: h a: a mark: mark ma: ma r: r skip: skip ell: ell [
    <lisp: ''screen-lines!''>
    <arg: #scr type: ''Oop''>
    <arg: #r type: ''Oop''>
    <arg: #arr type: ''Oop''>
    | k empty idx s att |
    k := 0.
    empty := Lisp call: ''st-string'' with: ''''.
    [k < h] whileTrue: [idx := first + k. s := (idx >= 1 and: [idx <= (self oopSize: arr)]) ifTrue: [self oopAt: arr i: idx - 1] ifFalse: [empty]. att := idx = mark ifTrue: [ma] ifFalse: [a]. (Lisp call: ''bytes-obj?'' with: s) ifTrue: [self screenTextSkip: scr s: s x: x y: y + k a: att r: r mw: w pad: 1 skip: skip ell: ell] ifFalse: [self screenTextSkip: scr s: empty x: x y: y + k a: att r: r mw: w pad: 1 skip: 0 ell: 0]. k := k + 1]
  ]
  SysRtScreen class >> runPrim5: n argc: argc [
    <lisp: ''run-prim5!''>
    | rcv a b v i s x y a2 r mw pad count str arr first x2 y2 w h a3 mark ma r2 skip k col i2 d s2 st out a4 i3 sp line attrs x3 y3 skip2 w2 r3 src x4 y4 r4 r5 v2 k2 k3 s3 a5 i4 j arr2 i5 len ok v3 a6 s4 p j2 c k4 s5 d2 k5 c2 kk m o o2 a7 b2 k6 m2 i6 j3 a8 e c3 p2 k7 cnt s6 arr3 p3 w3 k8 i7 c4 k9 |
    rcv := self arg: argc i: 0.
    n caseOf: {[150] -> [a := self arg: argc i: 1. b := self arg: argc i: 2. v := self arg: argc i: 3. ((self isPtrArray: rcv) and: [((Lisp call: ''fixed-of'' with: rcv) = 0) and: [(self isInt: a) and: [(self isInt: b) and: [((self isFrozen: rcv) not) and: [((self intVal: a) >= 1) and: [(self intVal: b) <= (self oopSize: rcv)]]]]]]) ifTrue: [i := (self intVal: a) - 1. self barrier: rcv. [i < (self intVal: b)] whileTrue: [self oopAtPut: rcv i: i v: v. i := i + 1]. ^self primReturn: argc v: rcv]. ^0]. [151] -> [s := self arg: argc i: 1. x := self arg: argc i: 2. y := self arg: argc i: 3. a2 := self arg: argc i: 4. r := self arg: argc i: 5. mw := self arg: argc i: 6. pad := self arg: argc i: 7. ((self isScreenOk: rcv) and: [(Lisp call: ''bytes-obj?'' with: s) and: [(self isInt: x) and: [(self isInt: y) and: [(self isInt: a2) and: [((self intVal: a2) >= 0) and: [(self isRectOk: r) and: [self isInt: mw]]]]]]]) ifTrue: [^self primReturn: argc v: (self stInt: (self screenText: rcv s: s x: (self intVal: x) y: (self intVal: y) a: (self intVal: a2) r: r mw: (self intVal: mw) pad: pad = (Lisp at: ''st-true'')))]. ^0]. [152] -> [(self isScreenOk: rcv) ifTrue: [count := self screenRender: rcv. Lisp call: ''gc-ensure!'' with: 64 + (SysRtBase sbLen: (Lisp at: ''scr-sb'')). str := Lisp call: ''st-string'' with: (SysRtBase sbStr: (Lisp at: ''scr-sb'')). self oopAtPut: (self arg: argc i: 0) i: self scrLast v: (self stInt: count). ^self primReturn: argc v: str]. ^0]. [154] -> [arr := self arg: argc i: 1. first := self arg: argc i: 2. x2 := self arg: argc i: 3. y2 := self arg: argc i: 4. w := self arg: argc i: 5. h := self arg: argc i: 6. a3 := self arg: argc i: 7. mark := self arg: argc i: 8. ma := self arg: argc i: 9. r2 := self arg: argc i: 10. skip := self arg: argc i: 11. ((self isScreenOk: rcv) and: [(self isPtrArray: arr) and: [((Lisp call: ''fixed-of'' with: arr) = 0) and: [(self isInt: first) and: [(self isInt: x2) and: [(self isInt: y2) and: [(self isInt: w) and: [(self isInt: h) and: [(self isInt: a3) and: [(self isInt: mark) and: [(self isInt: ma) and: [(self isInt: skip) and: [((self intVal: a3) >= 0) and: [((self intVal: ma) >= 0) and: [((self intVal: skip) >= 0) and: [self isRectOk: r2]]]]]]]]]]]]]]]) ifTrue: [Lisp call: ''gc-ensure!'' with: 64. first := self arg: argc i: 2. x2 := self arg: argc i: 3. y2 := self arg: argc i: 4. w := self arg: argc i: 5. h := self arg: argc i: 6. a3 := self arg: argc i: 7. mark := self arg: argc i: 8. ma := self arg: argc i: 9. skip := self arg: argc i: 11. self screenLines: (self arg: argc i: 0) arr: (self arg: argc i: 1) first: (self intVal: first) x: (self intVal: x2) y: (self intVal: y2) w: (self intVal: w) h: (self intVal: h) a: (self intVal: a3) mark: (self intVal: mark) ma: (self intVal: ma) r: (self arg: argc i: 10) skip: (self intVal: skip) ell: (self arg: argc i: 12) = (Lisp at: ''st-true''). ^self primReturn: argc v: (self arg: argc i: 0)]. ^0]. [155] -> [k := self arg: argc i: 1. ((Lisp call: ''bytes-obj?'' with: rcv) and: [self isInt: k]) ifTrue: [^self primReturn: argc v: (self stInt: (Lisp call: ''u8-width-upto'' with: rcv with: (self max: (self intVal: k) b: 0)))]. ^0]. [156] -> [col := self arg: argc i: 1. ((Lisp call: ''bytes-obj?'' with: rcv) and: [self isInt: col]) ifTrue: [^self primReturn: argc v: (self stInt: (Lisp call: ''u8-byte-at-column'' with: rcv with: (self intVal: col)))]. ^0]. [261] -> [i2 := self arg: argc i: 1. d := self arg: argc i: 2. ((Lisp call: ''bytes-obj?'' with: rcv) and: [(self isInt: i2) and: [(self isInt: d) and: [((self intVal: i2) >= 0) and: [(self intVal: i2) <= (self oopSize: rcv)]]]]) ifTrue: [^self primReturn: argc v: (self stInt: ((self intVal: d) > 0 ifTrue: [Lisp call: ''u8-next-char'' with: rcv with: (self intVal: i2)] ifFalse: [Lisp call: ''u8-prev-char'' with: rcv with: (self intVal: i2)]))]. ^0]. [179] -> [s2 := self arg: argc i: 1. st := self arg: argc i: 2. ((Lisp call: ''bytes-obj?'' with: s2) and: [(self isInt: st) and: [((self intVal: st) >= 0) and: [(self intVal: st) <= 2]]]) ifTrue: [out := self hlScan: s2 state: (self intVal: st). Lisp call: ''gc-ensure!'' with: 64 + (8 * (Memory at: (Lisp at: ''hl-out'') + 8)). a4 := Lisp call: ''array-new'' with: 1 + (Memory at: (Lisp at: ''hl-out'') + 8). i3 := 0. self oopAtPut: a4 i: 0 v: (self stInt: out). [i3 < (Memory at: (Lisp at: ''hl-out'') + 8)] whileTrue: [self oopAtPut: a4 i: i3 + 1 v: (self stInt: (SysRtBase vecGet: (Lisp at: ''hl-out'') i: i3)). i3 := i3 + 1]. ^self primReturn: argc v: a4]. ^0]. [180] -> [sp := self arg: argc i: 1. line := self arg: argc i: 2. attrs := self arg: argc i: 3. x3 := self arg: argc i: 4. y3 := self arg: argc i: 5. skip2 := self arg: argc i: 6. w2 := self arg: argc i: 7. r3 := self arg: argc i: 8. ((self isScreenOk: rcv) and: [(self isPtrArray: sp) and: [((Lisp call: ''fixed-of'' with: sp) = 0) and: [(Lisp call: ''bytes-obj?'' with: line) and: [(self isPtrArray: attrs) and: [((Lisp call: ''fixed-of'' with: attrs) = 0) and: [(self isInt: x3) and: [(self isInt: y3) and: [(self isInt: skip2) and: [(self isInt: w2) and: [self isRectOk: r3]]]]]]]]]]) ifTrue: [self screenRecolor: rcv sp: sp line: line attrs: attrs x: (self intVal: x3) y: (self intVal: y3) skip: (self intVal: skip2) w: (self intVal: w2) r: r3. ^self primReturn: argc v: rcv]. ^0]. [271] -> [src := self arg: argc i: 1. x4 := self arg: argc i: 2. y4 := self arg: argc i: 3. r4 := self arg: argc i: 4. ((self isScreenOk: rcv) and: [(self isScreenOk: src) and: [(self isInt: x4) and: [(self isInt: y4) and: [self isRectOk: r4]]]]) ifTrue: [self screenBlit: rcv src: src x: (self intVal: x4) y: (self intVal: y4) r: r4. ^self primReturn: argc v: rcv]. ^0]. [153] -> [r5 := self arg: argc i: 1. v2 := self arg: argc i: 2. ((self isScreenOk: rcv) and: [(self isRectOk: r5) and: [(self isInt: v2) and: [(self intVal: v2) >= 0]]]) ifTrue: [self screenFill: rcv r: r5 v: (self intVal: v2). ^self primReturn: argc v: rcv]. ^0]. [252] -> [k2 := self arg: argc i: 1. ((Lisp call: ''bytes-obj?'' with: rcv) and: [self isInt: k2]) ifTrue: [(self intVal: k2) = 1 ifTrue: [^self primReturn: argc v: (self stInt: (Lisp call: ''u8-count'' with: rcv))]. (self intVal: k2) = 2 ifTrue: [^self primReturn: argc v: ((Lisp call: ''u8-valid?'' with: rcv) ifTrue: [(Lisp at: ''st-true'')] ifFalse: [(Lisp at: ''st-false'')])]. (self intVal: k2) = 3 ifTrue: [^self primReturn: argc v: ((Lisp call: ''u8-ascii?'' with: rcv) ifTrue: [(Lisp at: ''st-true'')] ifFalse: [(Lisp at: ''st-false'')])]. ^0]. ^0]. [253] -> [(Lisp call: ''bytes-obj?'' with: rcv) ifTrue: [k3 := Lisp call: ''u8-count'' with: rcv. Lisp call: ''gc-ensure!'' with: 64 + (8 * k3). s3 := self arg: argc i: 0. a5 := Lisp call: ''array-new'' with: k3. i4 := 0. j := 0. [j < k3] whileTrue: [self oopAtPut: a5 i: j v: (self stInt: (Lisp call: ''u8-decode'' with: s3 with: i4)). i4 := (Lisp at: ''u8-next''). j := j + 1]. ^self primReturn: argc v: a5]. ^0]. [254] -> [arr2 := self arg: argc i: 1. ((self isPtrArray: arr2) and: [(Lisp call: ''fixed-of'' with: arr2) = 0]) ifTrue: [i5 := 0. len := 0. ok := 1. [ok and: [i5 < (self oopSize: arr2)]] whileTrue: [v3 := self oopAt: arr2 i: i5. ((self isInt: v3) and: [Lisp call: ''cp-valid?'' with: (self intVal: v3)]) ifTrue: [len := len + (Lisp call: ''u8-size'' with: (self intVal: v3))] ifFalse: [ok := 0]. i5 := i5 + 1]. ok ifTrue: [Lisp call: ''gc-ensure!'' with: 64 + len. a6 := self arg: argc i: 1. s4 := Lisp call: ''oop-alloc'' with: (Lisp at: ''cls-string'') with: self fmtBytes with: len. p := 0. j2 := 0. [j2 < (self oopSize: a6)] whileTrue: [c := self intVal: (self oopAt: a6 i: j2). Lisp call: ''u8-store!'' with: (s4 + 24) + p with: c. p := p + (Lisp call: ''u8-size'' with: c). j2 := j2 + 1]. ^self primReturn: argc v: s4]. ^0]. ^0]. [#(255 257)] -> [k4 := n = 255 ifTrue: [self arg: argc i: 1] ifFalse: [self stInt: 3]. ((Lisp call: ''bytes-obj?'' with: rcv) and: [(self isInt: k4) and: [((self intVal: k4) >= 1) and: [(self intVal: k4) <= 3]]]) ifTrue: [Lisp call: ''gc-ensure!'' with: 64 + (self oopSize: rcv). s5 := self arg: argc i: 0. k4 := n = 255 ifTrue: [self arg: argc i: 1] ifFalse: [self stInt: 3]. d2 := Lisp call: ''oop-alloc'' with: (Lisp at: ''cls-string'') with: self fmtBytes with: (self oopSize: s5). n = 255 ifTrue: [Lisp call: ''u8-case-into!'' with: s5 with: d2 with: (self intVal: k4)] ifFalse: [Lisp call: ''u8-reverse-into!'' with: s5 with: d2]. ^self primReturn: argc v: d2]. ^0]. [256] -> [k5 := self arg: argc i: 1. ((self isPtr: rcv) and: [((self oopClass: rcv) = (Lisp at: ''cls-character'')) and: [(self isInt: (self oopAt: rcv i: 0)) and: [self isInt: k5]]]) ifTrue: [c2 := self intVal: (self oopAt: rcv i: 0). kk := self intVal: k5. (kk = 1 or: [kk = 2]) ifTrue: [m := kk = 1 ifTrue: [Lisp call: ''cp-upper'' with: c2] ifFalse: [Lisp call: ''cp-lower'' with: c2]. m = c2 ifTrue: [^self primReturn: argc v: rcv]. Lisp call: ''gc-ensure!'' with: 64. ^self primReturn: argc v: (Lisp call: ''st-char'' with: m)]. kk = 3 ifTrue: [^self primReturn: argc v: ((Lisp call: ''cp-letter?'' with: c2) ifTrue: [(Lisp at: ''st-true'')] ifFalse: [(Lisp at: ''st-false'')])]. kk = 4 ifTrue: [^self primReturn: argc v: ((Lisp call: ''cp-is-upper?'' with: c2) ifTrue: [(Lisp at: ''st-true'')] ifFalse: [(Lisp at: ''st-false'')])]. kk = 5 ifTrue: [^self primReturn: argc v: ((Lisp call: ''cp-is-lower?'' with: c2) ifTrue: [(Lisp at: ''st-true'')] ifFalse: [(Lisp at: ''st-false'')])]. kk = 6 ifTrue: [^self primReturn: argc v: (self stInt: (Lisp call: ''cp-width'' with: c2))]. ^0]. ^0]. [260] -> [o := self arg: argc i: 1. ((self isPtr: rcv) and: [(self oopClass: rcv) = (Lisp at: ''cls-character'')]) ifTrue: [^self primReturn: argc v: ((o = rcv or: [(self isPtr: o) and: [((self oopClass: o) = (Lisp at: ''cls-character'')) and: [(self oopAt: o i: 0) = (self oopAt: rcv i: 0)]]]) ifTrue: [(Lisp at: ''st-true'')] ifFalse: [(Lisp at: ''st-false'')])]. ^0]. [#(262 263)] -> [o2 := self arg: argc i: 1. ((Lisp call: ''bytes-obj?'' with: rcv) and: [Lisp call: ''bytes-obj?'' with: o2]) ifTrue: [a7 := self oopSize: rcv. b2 := self oopSize: o2. k6 := 0. m2 := self min: a7 b: b2. n = 262 ifTrue: [[k6 < m2 and: [(self oopByteAt: rcv i: k6) = (self oopByteAt: o2 i: k6)]] whileTrue: [k6 := k6 + 1]] ifFalse: [[k6 < m2 and: [(self oopByteAt: rcv i: (a7 - k6) - 1) = (self oopByteAt: o2 i: (b2 - k6) - 1)]] whileTrue: [k6 := k6 + 1]]. ^self primReturn: argc v: (self stInt: k6)]. ^0]. [264] -> [i6 := self arg: argc i: 1. j3 := self arg: argc i: 2. ((Lisp call: ''bytes-obj?'' with: rcv) and: [(self isInt: i6) and: [(self isInt: j3) and: [((self intVal: i6) >= 1) and: [(self intVal: j3) <= (self oopSize: rcv)]]]]) ifTrue: [a8 := (self intVal: i6) - 1. e := self intVal: j3. cnt := a8 < e ifTrue: [c3 := 0. p2 := a8. [p2 < e] whileTrue: [k7 := Memory in: (rcv + 24) + p2 count: e - p2 find: ''
'' count: 1. k7 < 0 ifTrue: [p2 := e] ifFalse: [c3 := c3 + 1. p2 := (p2 + k7) + 1]]. c3] ifFalse: [0]. Lisp call: ''gc-ensure!'' with: 64 + (8 * cnt). s6 := self arg: argc i: 0. arr3 := Lisp call: ''array-new'' with: cnt. p3 := a8. w3 := 0. [w3 < cnt] whileTrue: [k8 := Memory in: (s6 + 24) + p3 count: e - p3 find: ''
'' count: 1. self oopAtPut: arr3 i: w3 v: (self stInt: p3 + k8). p3 := (p3 + k8) + 1. w3 := w3 + 1]. ^self primReturn: argc v: arr3]. ^0]. [259] -> [i7 := self arg: argc i: 1. ((Lisp call: ''bytes-obj?'' with: rcv) and: [(self isInt: i7) and: [((self intVal: i7) >= 1) and: [(self intVal: i7) <= (self oopSize: rcv)]]]) ifTrue: [c4 := Lisp call: ''u8-decode'' with: rcv with: (self intVal: i7) - 1. ^self primReturn: argc v: (self stInt: (c4 * 8) + ((Lisp at: ''u8-next'') - ((self intVal: i7) - 1)))]. ^0]. [258] -> [k9 := self arg: argc i: 1. ((Lisp call: ''bytes-obj?'' with: rcv) and: [(self isInt: k9) and: [(self intVal: k9) >= 0]]) ifTrue: [^self primReturn: argc v: (self stInt: (Lisp call: ''u8-byte-index'' with: rcv with: (self intVal: k9)))]. ^0]} otherwise: [^(Lisp at: ''prim-unknown'')]
  ]
  SysRtScreen class >> isFrozen: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(self isPtr: o) and: [(Memory at: o + 16) bitAnd: 8]
  ]
  SysRtScreen class >> barrier: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^((Memory at: o + 16) bitAnd: 72) ifTrue: [Lisp call: ''barrier-hit!'' with: o] ifFalse: [0]
  ]
  SysRtScreen class >> oopAtPut: o i: i v: v [
    <inline>
    <barrier>
    <arg: #o type: ''Oop''>
    <arg: #v type: ''Oop''>
    | p |
    p := o + (24 + (8 * i)).
    Memory at: p put: v.
    ^Lisp call: ''wb-at!'' with: o with: p with: v
  ]
  SysRtScreen class >> fmtBytes [ <constant> ^1 ]
  SysRtScreen class >> scrLast [ <constant> ^7 ]
  SysRtScreen class >> scrCon [ <constant> ^6 ]
  SysRtScreen class >> scrCy [ <constant> ^5 ]
  SysRtScreen class >> scrCx [ <constant> ^4 ]

]' ]
  "57-opstats.lisp et 57-profile.lisp : statistiques des opcodes et profileur (prof-counting? et run-prim9!, qui lisent l'invariant inv-no-profiler, ajoutées à l'étape 10d ; opst-start!, prof-key-add! et prof-data-array ajoutées à l'étape 10b, #310)"
  SysRuntime class >> statsSource [ ^'SysModule subclass: SysRtStats [
  SysRtStats class >> opstCell: i k: k [
    <lisp: ''opst-cell''>
    ^(Lisp at: ''opst-sites'') + (8 * ((7 * i) + k))
  ]
  SysRtStats class >> opstSite: a argc: argc [
    <lisp: ''opst-site!''>
    | cls i done key n k seen |
    cls := self oopClass: (self oopAt: (Lisp at: ''ip-ctx'') i: (Lisp at: ''ip-sp'') - (argc + 1)).
    i := ((a >> 3) bitXor: (a >> 15)) bitAnd: (self opstNsites - 1).
    done := 0.
    [done not] whileTrue: [key := Memory at: (self opstCell: i k: 0). key = a ifTrue: [done := 1] ifFalse: [key = 0 ifTrue: [(4 * (Lisp at: ''opst-used'')) < (3 * self opstNsites) ifTrue: [Memory at: (self opstCell: i k: 0) put: a. Lisp at: ''opst-used'' put: (Lisp at: ''opst-used'') + 1. done := 1] ifFalse: [Lisp at: ''opst-lost'' put: (Lisp at: ''opst-lost'') + 1. i := -1. done := 1]] ifFalse: [i := (i + 1) bitAnd: (self opstNsites - 1)]]].
    i >= 0 ifTrue: [n := Memory at: (self opstCell: i k: 6). k := 0. seen := 0. Memory at: (self opstCell: i k: 1) put: (Memory at: (self opstCell: i k: 1)) + 1. [k < n and: [(k < 4) and: [seen not]]] whileTrue: [(Memory at: (self opstCell: i k: 2 + k)) = cls ifTrue: [seen := 1]. k := k + 1]. (seen not and: [n < 5]) ifTrue: [n < 4 ifTrue: [Memory at: (self opstCell: i k: 2 + n) put: (cls as: ''Word'')]. ^Memory at: (self opstCell: i k: 6) put: n + 1]. ^0].
    ^0
  ]
  SysRtStats class >> opstReturn [
    <lisp: ''opst-return!''>
    | sender meta |
    sender := self oopAt: (Lisp at: ''ip-ctx'') i: self cSender.
    meta := Memory at: (Lisp at: ''ip-ctx'') + 16.
    Lisp at: ''opst-ret'' put: (Lisp at: ''opst-ret'') + 1.
    ((meta bitAnd: self metaEscaped) ~= 0 or: [((Lisp at: ''ip-ctx'') < (Lisp at: ''nur-lo'')) or: [(Lisp at: ''ip-ctx'') >= (Lisp at: ''nur-hi'')]]) ifTrue: [Lisp at: ''opst-ret-keep'' put: (Lisp at: ''opst-ret-keep'') + 1].
    sender = (Lisp at: ''st-nil'') ifTrue: [Lisp at: ''opst-ret-base'' put: (Lisp at: ''opst-ret-base'') + 1. ^0].
    (self oopAt: sender i: self cMethod) = (self oopAt: (Lisp at: ''ip-ctx'') i: self cMethod) ifTrue: [Lisp at: ''opst-ret-same'' put: (Lisp at: ''opst-ret-same'') + 1].
    (sender < (Lisp at: ''nur-lo'') or: [sender >= (Lisp at: ''nur-hi'')]) ifTrue: [Lisp at: ''opst-ret-old'' put: (Lisp at: ''opst-ret-old'') + 1. ^0].
    ^0
  ]
  SysRtStats class >> opstOpH [
    <lisp: ''opst-op-h''>
    | a op p x y fn |
    a := ((Lisp at: ''ip-code'') as: ''Word'') + ((Lisp at: ''ip-pc'') - 1).
    op := Memory u8At: a.
    Memory at: (Lisp at: ''opst-ops'') + (op * 8) put: (Memory at: (Lisp at: ''opst-ops'') + (op * 8)) + 1.
    p := ((Lisp at: ''opst-prev'') * 256) + op.
    Memory at: (Lisp at: ''opst-pairs'') + (p * 8) put: (Memory at: (Lisp at: ''opst-pairs'') + (p * 8)) + 1.
    Lisp at: ''opst-prev'' put: op.
    Lisp at: ''opst-total'' put: (Lisp at: ''opst-total'') + 1.
    (op = self opSend or: [(op = self opSuperSend) or: [op = self opSendSpecial]]) ifTrue: [self opstSite: a argc: (Memory u8At: a + 2)] ifFalse: [(op = self opSendArith or: [op = self opIntArith]) ifTrue: [x := self oopAt: (Lisp at: ''ip-ctx'') i: (Lisp at: ''ip-sp'') - 2. y := self oopAt: (Lisp at: ''ip-ctx'') i: (Lisp at: ''ip-sp'') - 1. ((Memory u8At: a + 2) = 9 or: [(self isInt: x) and: [self isInt: y]]) ifTrue: [Lisp at: ''opst-arith-fast'' put: (Lisp at: ''opst-arith-fast'') + 1] ifFalse: [self opstSite: a argc: 1]] ifFalse: [(op = self opReturnTop or: [(op = self opReturnSelf) or: [op = self opBlockReturn]]) ifTrue: [self opstReturn]]].
    fn := Memory at: (Lisp at: ''opst-saved'') + (op * 8).
    ^fn value
  ]
  SysRtStats class >> opstPct: n total: total [
    <lisp: ''opst-pct!''>
    | pm |
    pm := total > 0 ifTrue: [((n * 1000) + (total quo: 2)) quo: total] ifFalse: [0].
    Lisp call: ''put-int'' with: (pm quo: 10).
    Lisp call: ''st-putc'' with: 46.
    Lisp call: ''put-int'' with: (pm rem: 10).
    ^Lisp call: ''st-putc'' with: 37
  ]
  SysRtStats class >> opstName: op [
    <lisp: ''opst-name!''>
    op < (Memory at: (Lisp at: ''op-names'') + 8) ifTrue: [^Lisp call: ''st-puts'' with: (SysRtBase vecGet: (Lisp at: ''op-names'') i: op)].
    op = self stjitOp ifTrue: [^Lisp call: ''st-puts'' with: ''(jit)''].
    op = self stepOp ifTrue: [^Lisp call: ''st-puts'' with: ''(pas)''].
    op = self optDeadOp ifTrue: [^Lisp call: ''st-puts'' with: ''(opt-dead)''].
    Lisp call: ''st-puts'' with: ''#''.
    ^Lisp call: ''put-int'' with: op
  ]
  SysRtStats class >> opstLine: n total: total [
    <lisp: ''opst-line!''>
    Lisp call: ''st-puts'' with: ''  ''.
    self opstPct: n total: total.
    Lisp call: ''st-puts'' with: ''  ''.
    Lisp call: ''put-int'' with: n.
    ^Lisp call: ''st-puts'' with: ''  ''
  ]
  SysRtStats class >> opstTop: v n: n k: k pairs: pairs [
    <lisp: ''opst-top!''>
    | taken j best bv i |
    taken := SysRtBase xmalloc: 8 * n.
    j := 0.
    Memory fill: taken words: n with: 0.
    [j < k] whileTrue: [best := -1. bv := 0. i := 0. [i < n] whileTrue: [((Memory at: taken + (i * 8)) = 0 and: [(Memory at: v + (i * 8)) > bv]) ifTrue: [best := i. bv := Memory at: v + (i * 8)]. i := i + 1]. best < 0 ifTrue: [j := k] ifFalse: [Memory at: taken + (best * 8) put: 1. self opstLine: bv total: (Lisp at: ''opst-total''). pairs ifTrue: [self opstName: (best quo: 256). Lisp call: ''st-puts'' with: '' ''. self opstName: (best rem: 256)] ifFalse: [self opstName: best]. Lisp call: ''st-putc'' with: 10. j := j + 1]].
    ^SysRtBase free: taken
  ]
  SysRtStats class >> opstReport [
    <lisp: ''opst-report!''>
    | bCalls bSites i calls n c |
    (Lisp at: ''opst-on'') ifTrue: [bCalls := SysRtBase xmalloc: 40. bSites := SysRtBase xmalloc: 40. i := 0. calls := 0. Memory fill: bCalls words: 5 with: 0. Memory fill: bSites words: 5 with: 0. Lisp call: ''st-puts'' with: ''--- opstats : ''. Lisp call: ''put-int'' with: (Lisp at: ''opst-total''). Lisp call: ''st-puts'' with: '' bytecodes interprétés''. Lisp call: ''st-putc'' with: 10. Lisp call: ''st-puts'' with: ''opcodes :''. Lisp call: ''st-putc'' with: 10. self opstTop: (Lisp at: ''opst-ops'') n: 256 k: 40 pairs: 0. Lisp call: ''st-puts'' with: ''paires (les 40 plus fréquentes) :''. Lisp call: ''st-putc'' with: 10. self opstTop: (Lisp at: ''opst-pairs'') n: 65536 k: 40 pairs: 1. [i < self opstNsites] whileTrue: [(Memory at: (self opstCell: i k: 0)) ifTrue: [n := (Memory at: (self opstCell: i k: 6)) - 1. c := Memory at: (self opstCell: i k: 1). Memory at: bCalls + (n * 8) put: (Memory at: bCalls + (n * 8)) + c. Memory at: bSites + (n * 8) put: (Memory at: bSites + (n * 8)) + 1. calls := calls + c]. i := i + 1]. Lisp call: ''st-puts'' with: ''envois avec recherche : ''. Lisp call: ''put-int'' with: calls. Lisp call: ''st-puts'' with: '' à ''. Lisp call: ''put-int'' with: (Lisp at: ''opst-used''). Lisp call: ''st-puts'' with: '' sites''. (Lisp at: ''opst-lost'') ifTrue: [Lisp call: ''st-puts'' with: '' (''. Lisp call: ''put-int'' with: (Lisp at: ''opst-lost''). Lisp call: ''st-puts'' with: '' non notés : table pleine)'']. Lisp call: ''st-putc'' with: 10. i := 0. [i < 5] whileTrue: [Lisp call: ''st-puts'' with: ''  ''. i < 4 ifTrue: [Lisp call: ''put-int'' with: i + 1. Lisp call: ''st-puts'' with: '' classe(s)''] ifFalse: [Lisp call: ''st-puts'' with: ''plus de 4'']. Lisp call: ''st-puts'' with: '' : ''. self opstPct: (Memory at: bCalls + (i * 8)) total: calls. Lisp call: ''st-puts'' with: '' des envois, ''. Lisp call: ''put-int'' with: (Memory at: bSites + (i * 8)). Lisp call: ''st-puts'' with: '' sites''. Lisp call: ''st-putc'' with: 10. i := i + 1]. Lisp call: ''st-puts'' with: ''SEND_ARITH entre entiers (ou ==), sans recherche : ''. Lisp call: ''put-int'' with: (Lisp at: ''opst-arith-fast''). Lisp call: ''st-putc'' with: 10. Lisp call: ''st-puts'' with: ''retours : ''. Lisp call: ''put-int'' with: (Lisp at: ''opst-ret''). Lisp call: ''st-putc'' with: 10. Lisp call: ''st-puts'' with: ''  vers la même méthode : ''. self opstPct: (Lisp at: ''opst-ret-same'') total: (Lisp at: ''opst-ret''). Lisp call: ''st-putc'' with: 10. Lisp call: ''st-puts'' with: ''  vers un appelant de l''''ancien tas : ''. self opstPct: (Lisp at: ''opst-ret-old'') total: (Lisp at: ''opst-ret''). Lisp call: ''st-putc'' with: 10. Lisp call: ''st-puts'' with: ''  depuis un contexte non recyclable (échappé ou ancien) : ''. self opstPct: (Lisp at: ''opst-ret-keep'') total: (Lisp at: ''opst-ret''). Lisp call: ''st-putc'' with: 10. Lisp call: ''st-puts'' with: ''  sans appelant (fin d''''un run! ou d''''un processus) : ''. self opstPct: (Lisp at: ''opst-ret-base'') total: (Lisp at: ''opst-ret''). Lisp call: ''st-putc'' with: 10. SysRtBase free: bCalls. ^SysRtBase free: bSites].
    ^0
  ]
  SysRtStats class >> instrCount [
    <lisp: ''instr-count''>
    ^Sys op: 74 p1: 0 l1: 2 p2: 0 l2: 0
  ]
  SysRtStats class >> peGet: e k: k [
    <lisp: ''pe-get''>
    ^SysRtBase vecGet: (Lisp at: ''prof-ev'') i: (6 * e) + k
  ]
  SysRtStats class >> peAdd: e k: k v: v [
    <lisp: ''pe-add!''>
    ^SysRtBase vecSet: (Lisp at: ''prof-ev'') i: (6 * e) + k x: (self peGet: e k: k) + v
  ]
  SysRtStats class >> profEdge: ck line: line mk: mk [
    <lisp: ''prof-edge!''>
    | h i e |
    h := ((((ck + 524288) * 1048576) + (line bitAnd: 1048575)) * 1048576) + (mk + 524288).
    i := SysRtBase hashGet: (Lisp at: ''prof-edges'') k: h.
    i ifTrue: [^i - 1].
    e := (Lisp at: ''prof-nedges'').
    SysRtBase vecPush: (Lisp at: ''prof-ev'') x: ck.
    SysRtBase vecPush: (Lisp at: ''prof-ev'') x: line.
    SysRtBase vecPush: (Lisp at: ''prof-ev'') x: mk.
    SysRtBase vecPush: (Lisp at: ''prof-ev'') x: 0.
    SysRtBase vecPush: (Lisp at: ''prof-ev'') x: 0.
    SysRtBase vecPush: (Lisp at: ''prof-ev'') x: 0.
    SysRtBase vecPush: (Lisp at: ''prof-emax'') x: 0.
    Lisp at: ''prof-nedges'' put: e + 1.
    SysRtBase hashPut: (Lisp at: ''prof-edges'') k: h v: e + 1.
    ^e
  ]
  SysRtStats class >> profHookEnd: t0 [
    <lisp: ''prof-hook-end!''>
    | d |
    d := (self instrCount) - t0.
    Lisp at: ''prof-excl'' put: (Lisp at: ''prof-excl'') + d.
    Lisp at: ''prof-ovh'' put: (Lisp at: ''prof-ovh'') + d
  ]
  SysRtStats class >> profEdgeTo: m [
    <lisp: ''prof-edge-to!''>
    <arg: #m type: ''Oop''>
    | c |
    c := self oopAt: (Lisp at: ''ip-ctx'') i: self cMethod.
    ^self profEdge: (self profKey: c) line: (self profLine: c pos: (Lisp at: ''ip-pc'') - 1) mk: (self profKey: m)
  ]
  SysRtStats class >> profCall: m [
    <lisp: ''prof-call!''>
    <arg: #m type: ''Oop''>
    | t0 |
    t0 := self instrCount.
    self peAdd: (self profEdgeTo: m) k: 3 v: 1.
    ^self profHookEnd: t0
  ]
  SysRtStats class >> profPrim: m p: p argc: argc [
    <lisp: ''prof-prim!''>
    <arg: #m type: ''Oop''>
    | t0 e s0 o0 g0 sa0 a1 t1 r t2 d |
    (p >= self primBlockValue and: [p <= (self primBlockValue + 4)]) ifTrue: [^Lisp call: ''do-prim!'' with: p with: argc].
    t0 := self instrCount.
    e := self profEdgeTo: m.
    self profHookEnd: t0.
    s0 := (Lisp at: ''prof-total'').
    o0 := (Lisp at: ''prof-ovh'').
    g0 := (Lisp at: ''prof-gc-total'').
    sa0 := (Lisp at: ''prof-total-alloc'').
    a1 := Lisp call: ''alloc-total''.
    t1 := self instrCount.
    r := Lisp call: ''do-prim!'' with: p with: argc.
    t2 := self instrCount.
    r ifTrue: [self peAdd: e k: 3 v: 1. d := self max: 0 b: (((t2 - t1) - ((Lisp at: ''prof-total'') - s0)) - ((Lisp at: ''prof-ovh'') - o0)) - ((Lisp at: ''prof-gc-total'') - g0). d > (SysRtBase vecGet: (Lisp at: ''prof-emax'') i: e) ifTrue: [SysRtBase vecSet: (Lisp at: ''prof-emax'') i: e x: d]. self peAdd: e k: 4 v: d. self peAdd: e k: 5 v: (self max: 0 b: ((Lisp call: ''alloc-total'') - a1) - ((Lisp at: ''prof-total-alloc'') - sa0))].
    self profHookEnd: t2.
    ^r
  ]
  SysRtStats class >> runOuterPush [
    <lisp: ''run-outer-push!''>
    (Lisp at: ''run-outer'') = 0 ifTrue: [Lisp at: ''run-outer'' put: (SysRtBase vecNew)].
    ((Lisp at: ''prof-on'') and: [((Lisp at: ''run-level'') > 0) and: [(Lisp at: ''ip-ctx'')]]) ifTrue: [SysRtBase vecPush: (Lisp at: ''run-outer'') x: (Memory at: (Lisp at: ''st-roots'') + 8). Lisp call: ''root-add!'' with: (Lisp at: ''ip-ctx''). SysRtBase vecPush: (Lisp at: ''run-outer'') x: (Lisp at: ''ip-pc''). SysRtBase vecPush: (Lisp at: ''run-outer'') x: (Memory at: (Lisp at: ''st-roots'') + 8). ^Lisp call: ''root-add!'' with: ((Lisp at: ''ip-proc'') ifTrue: [(Lisp at: ''ip-proc'')] ifFalse: [(Lisp at: ''st-nil'')])].
    ^SysRtBase vecPush: (Lisp at: ''run-outer'') x: -1
  ]
  SysRtStats class >> runOuterPop [
    <lisp: ''run-outer-pop!''>
    | n ri |
    n := Memory at: (Lisp at: ''run-outer'') + 8.
    (SysRtBase vecGet: (Lisp at: ''run-outer'') i: n - 1) = -1 ifTrue: [^Memory at: (Lisp at: ''run-outer'') + 8 put: n - 1].
    ri := SysRtBase vecGet: (Lisp at: ''run-outer'') i: n - 3.
    Memory at: (Lisp at: ''run-outer'') + 8 put: n - 3.
    (Memory at: (Lisp at: ''st-roots'') + 8) = (ri + 2) ifTrue: [^Memory at: (Lisp at: ''st-roots'') + 8 put: ri].
    SysRtBase vecSet: (Lisp at: ''st-roots'') i: ri x: (Lisp at: ''st-nil'').
    ^SysRtBase vecSet: (Lisp at: ''st-roots'') i: ri + 1 x: (Lisp at: ''st-nil'')
  ]
  SysRtStats class >> pnGet: n k: k [
    <lisp: ''pn-get''>
    ^SysRtBase vecGet: (Lisp at: ''prof-nodes'') i: (7 * n) + k
  ]
  SysRtStats class >> pnSet: n k: k v: v [
    <lisp: ''pn-set!''>
    ^SysRtBase vecSet: (Lisp at: ''prof-nodes'') i: (7 * n) + k x: v
  ]
  SysRtStats class >> pnNew: key line: line parent: parent [
    <lisp: ''pn-new!''>
    | n i |
    n := (Lisp at: ''prof-nnodes'').
    i := 0.
    (7 * (n + 1)) >= (Memory at: (Lisp at: ''prof-nodes'') + 8) ifTrue: [[i < 7] whileTrue: [SysRtBase vecPush: (Lisp at: ''prof-nodes'') x: 0. i := i + 1]].
    Lisp at: ''prof-nnodes'' put: n + 1.
    self pnSet: n k: 0 v: key.
    self pnSet: n k: 1 v: line.
    self pnSet: n k: 2 v: parent.
    self pnSet: n k: 3 v: 0.
    self pnSet: n k: 4 v: 0.
    self pnSet: n k: 5 v: 0.
    self pnSet: n k: 6 v: 0.
    ^n
  ]
  SysRtStats class >> pnChild: p key: key line: line [
    <lisp: ''pn-child!''>
    | c r n |
    c := self pnGet: p k: 3.
    r := 0.
    [c and: [r = 0]] whileTrue: [((self pnGet: c k: 0) = key and: [(self pnGet: c k: 1) = line]) ifTrue: [r := c] ifFalse: [c := self pnGet: c k: 4]].
    r ifTrue: [^r].
    (Lisp at: ''prof-nnodes'') >= (Lisp at: ''prof-max-nodes'') ifTrue: [^p].
    n := self pnNew: key line: line parent: p.
    self pnSet: n k: 4 v: (self pnGet: p k: 3).
    self pnSet: p k: 3 v: n.
    ^n
  ]
  SysRtStats class >> profKey: o [
    <lisp: ''prof-key''>
    <arg: #o type: ''Oop''>
    | k |
    k := SysRtBase hashGet: (Lisp at: ''prof-index'') k: (Lisp call: ''oop-oid'' with: o).
    k ifTrue: [^k].
    ^Lisp call: ''prof-key-add!'' with: (Lisp call: ''oop-oid'' with: o) with: o
  ]
  SysRtStats class >> profProcKeyOf: p [
    <lisp: ''prof-proc-key-of''>
    <arg: #p type: ''Oop''>
    | k a |
    k := SysRtBase hashGet: (Lisp at: ''prof-index'') k: (Lisp call: ''oop-oid'' with: p).
    k ifTrue: [^k].
    a := Lisp call: ''array-new'' with: 3.
    Lisp call: ''oop-at-put!'' with: a with: 0 with: (Lisp call: ''st-symbol'' with: ''process'').
    Lisp call: ''oop-at-put!'' with: a with: 1 with: (self oopAt: p i: 3).
    Lisp call: ''oop-at-put!'' with: a with: 2 with: (self stInt: (Lisp call: ''oop-oid'' with: p)).
    ^Lisp call: ''prof-key-add!'' with: (Lisp call: ''oop-oid'' with: p) with: a
  ]
  SysRtStats class >> profLine: m pos: pos [
    <lisp: ''prof-line''>
    <arg: #m type: ''Oop''>
    | ls best i n |
    ls := self oopAt: m i: self mLines.
    best := 0.
    ((self isPtr: ls) and: [ls ~= (Lisp at: ''st-nil'')]) ifTrue: [i := 0. n := self oopSize: ls. [i < n] whileTrue: [(self intVal: (self oopAt: ls i: i)) <= pos ifTrue: [best := self intVal: (self oopAt: ls i: i + 1). i := i + 2] ifFalse: [i := n]]].
    ^best
  ]
  SysRtStats class >> profProcKey [
    <lisp: ''prof-proc-key''>
    (Lisp at: ''ip-proc'') = 0 ifTrue: [^(Lisp at: ''prof-key-main'')].
    (Lisp at: ''ip-proc'') = (Lisp at: ''st-idle-proc'') ifTrue: [^(Lisp at: ''prof-key-idle'')].
    ^self profProcKeyOf: (Lisp at: ''ip-proc'')
  ]
  SysRtStats class >> profPushFrames: c pc: pc [
    <lisp: ''prof-push-frames!''>
    <var: #c2 type: ''Oop''>
    <arg: #c type: ''Oop''>
    | c2 pc2 m |
    c2 := c.
    pc2 := pc.
    [c2 and: [(c2 ~= (Lisp at: ''st-nil'')) and: [(self isPtr: c2) and: [(Memory at: (Lisp at: ''prof-frames'') + 8) < (2 * (Lisp at: ''prof-max-depth''))]]]] whileTrue: [m := self oopAt: c2 i: self cMethod. (Lisp call: ''opt-prof-frames!'' with: m with: pc2 - 1) not ifTrue: [SysRtBase vecPush: (Lisp at: ''prof-frames'') x: (self profKey: m). SysRtBase vecPush: (Lisp at: ''prof-frames'') x: (self profLine: m pos: pc2 - 1)]. c2 := self oopAt: c2 i: self cSender. (c2 ~= (Lisp at: ''st-nil'') and: [self isPtr: c2]) ifTrue: [pc2 := self intVal: (self oopAt: c2 i: self cPc)]]
  ]
  SysRtStats class >> profGcCheck [
    <lisp: ''prof-gc-check!''>
    | t0 n0 m0 o0 |
    t0 := self instrCount.
    n0 := (Lisp at: ''gc-count'').
    m0 := (Lisp at: ''gc-minor-count'').
    o0 := (Lisp at: ''prof-ovh'').
    Lisp call: ''gc-check-slow-run!''.
    ^self profGcNote: t0 n0: n0 m0: m0 o0: o0
  ]
  SysRtStats class >> profGcEnsure: bytes [
    <lisp: ''prof-gc-ensure!''>
    | t0 n0 m0 o0 |
    t0 := self instrCount.
    n0 := (Lisp at: ''gc-count'').
    m0 := (Lisp at: ''gc-minor-count'').
    o0 := (Lisp at: ''prof-ovh'').
    Lisp call: ''gc-ensure-slow-run!'' with: bytes.
    ^self profGcNote: t0 n0: n0 m0: m0 o0: o0
  ]
  SysRtStats class >> profGcNote: t0 n0: n0 m0: m0 o0: o0 [
    <lisp: ''prof-gc-note!''>
    | t1 cost full c e |
    t1 := self instrCount.
    cost := (t1 - t0) - ((Lisp at: ''prof-ovh'') - o0).
    full := ((Lisp at: ''gc-count'') - n0) > ((Lisp at: ''gc-minor-count'') - m0).
    (Lisp at: ''gc-count'') > n0 ifTrue: [((Lisp at: ''ip-ctx'') and: [self isPtr: (Lisp at: ''ip-ctx'')]) ifTrue: [c := self oopAt: (Lisp at: ''ip-ctx'') i: self cMethod. Lisp at: ''prof-gc-total'' put: (Lisp at: ''prof-gc-total'') + cost. e := self profEdge: (self profKey: c) line: (self profLine: c pos: (Lisp at: ''ip-pc'') - 1) mk: (full ifTrue: [(Lisp at: ''prof-key-gc-full'')] ifFalse: [(Lisp at: ''prof-key-gc-minor'')]). self peAdd: e k: 3 v: 1. self peAdd: e k: 4 v: cost]].
    ^self profHookEnd: t1
  ]
  SysRtStats class >> profSample [
    <lisp: ''prof-sample!''>
    | t0 w wa i me n i2 line s |
    t0 := self instrCount.
    (t0 - (Lisp at: ''prof-last'')) < ((Lisp at: ''prof-period'') quo: 2) ifTrue: [^0].
    w := self max: 0 b: (t0 - (Lisp at: ''prof-last'')) - (Lisp at: ''prof-excl'').
    wa := self max: 0 b: (Lisp call: ''alloc-total'') - (Lisp at: ''prof-last-alloc'').
    Lisp at: ''prof-excl'' put: 0.
    Lisp at: ''prof-total-alloc'' put: (Lisp at: ''prof-total-alloc'') + wa.
    Lisp at: ''prof-samples'' put: (Lisp at: ''prof-samples'') + 1.
    Lisp at: ''prof-total'' put: (Lisp at: ''prof-total'') + w.
    Memory at: (Lisp at: ''prof-frames'') + 8 put: 0.
    self profPushFrames: (Lisp at: ''ip-ctx'') pc: (Lisp at: ''ip-pc'').
    (Lisp at: ''run-outer'') ifTrue: [i := (Memory at: (Lisp at: ''run-outer'') + 8) - 1. me := (Lisp at: ''ip-proc'') ifTrue: [(Lisp at: ''ip-proc'')] ifFalse: [(Lisp at: ''st-nil'')]. [i >= 0] whileTrue: [(SysRtBase vecGet: (Lisp at: ''run-outer'') i: i) = -1 ifTrue: [i := i - 1] ifFalse: [(Lisp call: ''root-get'' with: (SysRtBase vecGet: (Lisp at: ''run-outer'') i: i)) = me ifTrue: [self profPushFrames: (Lisp call: ''root-get'' with: (SysRtBase vecGet: (Lisp at: ''run-outer'') i: i - 2)) pc: (SysRtBase vecGet: (Lisp at: ''run-outer'') i: i - 1)]. i := i - 3]]].
    n := self pnChild: 0 key: (self profProcKey) line: 0.
    i2 := (Memory at: (Lisp at: ''prof-frames'') + 8) - 2.
    line := 0.
    [i2 >= 0] whileTrue: [n := self pnChild: n key: (SysRtBase vecGet: (Lisp at: ''prof-frames'') i: i2) line: line. line := SysRtBase vecGet: (Lisp at: ''prof-frames'') i: i2 + 1. i2 := i2 - 2].
    s := self pnChild: n key: 0 line: line.
    self pnSet: s k: 5 v: (self pnGet: s k: 5) + w.
    self pnSet: s k: 6 v: (self pnGet: s k: 6) + wa.
    Sys quantum: (Lisp at: ''st-tick-period'').
    Lisp at: ''prof-last'' put: (self instrCount).
    Lisp at: ''prof-last-alloc'' put: (Lisp call: ''alloc-total'').
    Lisp at: ''prof-ovh'' put: (Lisp at: ''prof-ovh'') + ((Lisp at: ''prof-last'') - t0)
  ]
  SysRtStats class >> profStart: period counts: counts [
    <lisp: ''prof-start!''>
    Lisp at: ''prof-period'' put: (self max: 100 b: period).
    (Lisp at: ''prof-ev'') = 0 ifTrue: [Lisp at: ''prof-ev'' put: (SysRtBase vecNew)].
    Memory at: (Lisp at: ''prof-ev'') + 8 put: 0.
    (Lisp at: ''prof-emax'') = 0 ifTrue: [Lisp at: ''prof-emax'' put: (SysRtBase vecNew)].
    Memory at: (Lisp at: ''prof-emax'') + 8 put: 0.
    Lisp at: ''prof-nedges'' put: 0.
    Lisp at: ''prof-edges'' put: (SysRtBase hashNew: 0).
    Lisp at: ''prof-excl'' put: 0.
    Lisp at: ''prof-ovh'' put: 0.
    Lisp at: ''prof-total-alloc'' put: 0.
    Lisp at: ''prof-gc-total'' put: 0.
    (Lisp at: ''prof-nodes'') = 0 ifTrue: [Lisp at: ''prof-nodes'' put: (SysRtBase vecNew)].
    (Lisp at: ''prof-frames'') = 0 ifTrue: [Lisp at: ''prof-frames'' put: (SysRtBase vecNew)].
    Memory at: (Lisp at: ''prof-nodes'') + 8 put: 0.
    Lisp at: ''prof-nnodes'' put: 0.
    self pnNew: (Lisp at: ''prof-key-root'') line: 0 parent: 0.
    Lisp at: ''prof-index'' put: (SysRtBase hashNew: 0).
    Lisp at: ''prof-objs'' put: (Lisp call: ''array-new'' with: 256).
    Lisp at: ''prof-nobjs'' put: 0.
    Lisp at: ''prof-samples'' put: 0.
    Lisp at: ''prof-total'' put: 0.
    Lisp at: ''prof-on'' put: 1.
    Lisp at: ''prof-counting'' put: counts.
    Lisp call: ''mc-flush!''.
    Lisp call: ''st-retune!''.
    Lisp call: ''run-retune!''.
    Lisp at: ''prof-last-alloc'' put: (Lisp call: ''alloc-total'').
    Lisp at: ''prof-last'' put: (self instrCount)
  ]
  SysRtStats class >> profStop [
    <lisp: ''prof-stop!''>
    Lisp at: ''prof-on'' put: 0.
    Lisp at: ''prof-counting'' put: 0.
    Lisp call: ''st-retune!''.
    ^Lisp call: ''run-retune!''
  ]
  SysRtStats class >> isImm: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^o bitAnd: 3
  ]
  SysRtStats class >> oopFmt: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(Memory at: o + 16) bitAnd: 3
  ]
  SysRtStats class >> oopAt: o i: i [
    <inline>
    <arg: #o type: ''Oop''>
    <returns: ''Oop''>
    ^(Memory at: o + ((i + 3) * 8)) as: ''Oop''
  ]
  SysRtStats class >> stBool: b [
    <inline>
    <returns: ''Oop''>
    ^b ifTrue: [Lisp at: ''st-true''] ifFalse: [Lisp at: ''st-false'']
  ]
  SysRtStats class >> isPtr: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(o bitAnd: 3) not
  ]
  SysRtStats class >> isInt: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^o bitAnd: 1
  ]
  SysRtStats class >> oopByteAt: o i: i [
    <inline>
    <arg: #o type: ''Oop''>
    ^Memory u8At: (o + 24) + i
  ]
  SysRtStats class >> ctxAtPut: o i: i v: v [
    <inline>
    <barrier>
    <arg: #o type: ''Oop''>
    <arg: #v type: ''Oop''>
    ^Memory at: o + ((i + 3) * 8) put: v
  ]
  SysRtStats class >> max: a b: b [
    <inline>
    ^a > b ifTrue: [a] ifFalse: [b]
  ]
  SysRtStats class >> intVal: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^o >> 1
  ]
  SysRtStats class >> arg: argc i: i [
    <inline>
    <returns: ''Oop''>
    ^self oopAt: (Lisp at: ''ip-ctx'') i: (self argSlot: argc i: i)
  ]
  SysRtStats class >> argSlot: argc i: i [
    <inline>
    ^(Lisp at: ''ip-sp'') - ((argc - i) + 1)
  ]
  SysRtStats class >> push: v [
    <arg: #v type: ''Oop''>
    self ctxAtPut: (Lisp at: ''ip-ctx'') i: (Lisp at: ''ip-sp'') v: v.
    Lisp at: ''ip-sp'' put: (Lisp at: ''ip-sp'') + 1
  ]
  SysRtStats class >> oopSize: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(Memory at: o + 16) >> 8
  ]
  SysRtStats class >> min: a b: b [
    <inline>
    ^a < b ifTrue: [a] ifFalse: [b]
  ]
  SysRtStats class >> isFloat: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(o bitAnd: 7) = 2
  ]
  SysRtStats class >> oopClass: o [
    <inline>
    <arg: #o type: ''Oop''>
    <returns: ''Oop''>
    ^(o bitAnd: 3) = 0 ifTrue: [(Memory at: o) as: ''Oop''] ifFalse: [(o bitAnd: 1) = 1 ifTrue: [Lisp at: ''cls-smallint''] ifFalse: [Lisp at: ''cls-smallfloat'']]
  ]
  SysRtStats class >> oopByteAtPut: o i: i v: v [
    <inline>
    <arg: #o type: ''Oop''>
    ^Memory u8At: (o + 24) + i put: v
  ]
  SysRtStats class >> stInt: n [
    <inline>
    <returns: ''Oop''>
    ^((n << 1) bitOr: 1) as: ''Oop''
  ]
  SysRtStats class >> primReturn: argc v: v [
    <inline>
    <arg: #v type: ''Oop''>
    Lisp at: ''ip-sp'' put: (Lisp at: ''ip-sp'') - (argc + 1).
    self push: v.
    ^1
  ]
  SysRtStats class >> opIntArith [ <constant> ^33 ]
  SysRtStats class >> mLines [ <constant> ^9 ]
  SysRtStats class >> cMethod [ <constant> ^3 ]
  SysRtStats class >> cSender [ <constant> ^0 ]
  SysRtStats class >> primBlockValue [ <constant> ^100 ]
  SysRtStats class >> metaEscaped [ <constant> ^128 ]
  SysRtStats class >> opSendSpecial [ <constant> ^28 ]
  SysRtStats class >> opSuperSend [ <constant> ^16 ]
  SysRtStats class >> stjitOp [ <constant> ^255 ]
  SysRtStats class >> stepOp [ <constant> ^254 ]
  SysRtStats class >> opSend [ <constant> ^15 ]
  SysRtStats class >> opReturnSelf [ <constant> ^18 ]
  SysRtStats class >> opSendArith [ <constant> ^26 ]
  SysRtStats class >> cPc [ <constant> ^1 ]
  SysRtStats class >> opReturnTop [ <constant> ^17 ]
  SysRtStats class >> optDeadOp [ <constant> ^253 ]
  SysRtStats class >> opstNsites [ <constant> ^65536 ]
  SysRtStats class >> opBlockReturn [ <constant> ^19 ]
  SysRtStats class >> opstStart [
    <lisp: ''opst-start!''>
    <var: #o type: ''Oop''>
    | i o |
    (Lisp at: ''opst-on'') = 0 ifTrue: [i := 0. o := (0) as: ''Oop''. Lisp at: ''opst-on'' put: 1. Lisp at: ''opst-saved'' put: (SysRtBase xmalloc: 2048). Lisp at: ''opst-ops'' put: (SysRtBase xmalloc: 2048). Lisp at: ''opst-pairs'' put: (SysRtBase xmalloc: 8 * 65536). Lisp at: ''opst-sites'' put: (SysRtBase xmalloc: (8 * 7) * self opstNsites). Memory copyTo: (Lisp at: ''opst-saved'') from: (Lisp at: ''op-table'') count: 2048. [i < 256] whileTrue: [Memory at: (Lisp at: ''op-table'') + (i * 8) put: #opstOpH. i := i + 1]. Lisp call: ''op-hook!''. Lisp call: ''stjit-configure!'' with: 1. o := (Lisp call: ''heap-first'') as: ''Oop''. [o ~= 0] whileTrue: [((self isPtr: o) and: [((self oopClass: o) = (Lisp at: ''cls-method'')) and: [(self oopSize: o) > self mJit]]) ifTrue: [self oopAtPut: o i: self mJit v: (Lisp at: ''st-nil'')]. o := (Lisp call: ''heap-after'' with: o) as: ''Oop'']. ^Lisp call: ''ctx-cache!''].
    ^0
  ]
  SysRtStats class >> profKeyAdd: oid o: o [
    <lisp: ''prof-key-add!''>
    <arg: #o type: ''Oop''>
    | a |
    (Lisp at: ''prof-nobjs'') >= (self oopSize: (Lisp at: ''prof-objs'')) ifTrue: [a := Lisp call: ''array-new'' with: 2 * (self oopSize: (Lisp at: ''prof-objs'')). Lisp call: ''copy-elements!'' with: a with: 0 with: (Lisp at: ''prof-objs'') with: 0 with: (Lisp at: ''prof-nobjs''). Lisp at: ''prof-objs'' put: a].
    self oopAtPut: (Lisp at: ''prof-objs'') i: (Lisp at: ''prof-nobjs'') v: o.
    Lisp at: ''prof-nobjs'' put: (Lisp at: ''prof-nobjs'') + 1.
    SysRtBase hashPut: (Lisp at: ''prof-index'') k: oid v: (Lisp at: ''prof-nobjs'').
    ^(Lisp at: ''prof-nobjs'')
  ]
  SysRtStats class >> profDataArray [
    <lisp: ''prof-data-array''>
    <returns: ''Oop''>
    | r objs nodes edges maxes i b |
    Lisp call: ''gc-ensure!'' with: 512 + (8 * (((Lisp at: ''prof-nobjs'') + (6 * (Lisp at: ''prof-nnodes''))) + (7 * (Lisp at: ''prof-nedges'')))).
    r := Lisp call: ''array-new'' with: 8.
    objs := Lisp call: ''array-new'' with: (Lisp at: ''prof-nobjs'').
    nodes := Lisp call: ''array-new'' with: 6 * (Lisp at: ''prof-nnodes'').
    edges := Lisp call: ''array-new'' with: 6 * (Lisp at: ''prof-nedges'').
    maxes := Lisp call: ''array-new'' with: (Lisp at: ''prof-nedges'').
    i := 0.
    [i < (6 * (Lisp at: ''prof-nedges''))] whileTrue: [self ctxAtPut: edges i: i v: (self stInt: (SysRtBase vecGet: (Lisp at: ''prof-ev'') i: i)). i := i + 1].
    i := 0.
    [i < (Lisp at: ''prof-nedges'')] whileTrue: [self ctxAtPut: maxes i: i v: (self stInt: (SysRtBase vecGet: (Lisp at: ''prof-emax'') i: i)). i := i + 1].
    i := 0.
    Lisp call: ''copy-elements!'' with: objs with: 0 with: (Lisp at: ''prof-objs'') with: 0 with: (Lisp at: ''prof-nobjs'').
    [i < (Lisp at: ''prof-nnodes'')] whileTrue: [b := 6 * i. self ctxAtPut: nodes i: b v: (self stInt: (self pnGet: i k: 0)). self ctxAtPut: nodes i: b + 1 v: (self stInt: (self pnGet: i k: 1)). self ctxAtPut: nodes i: b + 2 v: (self stInt: (self pnGet: i k: 2)). self ctxAtPut: nodes i: b + 3 v: (self stInt: (self pnGet: i k: 5)). self ctxAtPut: nodes i: b + 4 v: (self stInt: (self pnGet: i k: 6)). self ctxAtPut: nodes i: b + 5 v: (self stInt: 0). i := i + 1].
    self oopAtPut: r i: 0 v: objs.
    self oopAtPut: r i: 1 v: nodes.
    self oopAtPut: r i: 2 v: (self stInt: (Lisp at: ''prof-samples'')).
    self oopAtPut: r i: 3 v: (self stInt: (Lisp at: ''prof-total'')).
    self oopAtPut: r i: 4 v: (self stInt: (Lisp at: ''prof-period'')).
    self oopAtPut: r i: 5 v: edges.
    self oopAtPut: r i: 6 v: (self stInt: (Lisp at: ''prof-ovh'')).
    self oopAtPut: r i: 7 v: maxes.
    ^r
  ]
  SysRtStats class >> oopAtPut: o i: i v: v [
    <inline>
    <barrier>
    <arg: #o type: ''Oop''>
    <arg: #v type: ''Oop''>
    | p |
    p := o + (24 + (8 * i)).
    Memory at: p put: v.
    ^Lisp call: ''wb-at!'' with: o with: p with: v
  ]
  SysRtStats class >> mJit [ <constant> ^11 ]

  SysRtStats class >> isProfCounting [
    <lisp: ''prof-counting?''>
    self invNoProfiler ifTrue: [^0].
    ^(Lisp at: ''prof-counting'')
  ]
  SysRtStats class >> runPrim9: n argc: argc [
    <lisp: ''run-prim9!''>
    | p c |
    n caseOf: {[267] -> [p := self arg: argc i: 1. c := self arg: argc i: 2. ((self isInt: p) not or: [((self intVal: p) < 1) or: [(c ~= (Lisp at: ''st-true'') and: [c ~= (Lisp at: ''st-false'')]) or: [self invNoProfiler and: [c = (Lisp at: ''st-true'')]]]]) ifTrue: [^0]. self profStart: (self intVal: p) counts: c = (Lisp at: ''st-true''). ^self primReturn: argc v: (self arg: argc i: 0)]. [268] -> [self profStop. ^self primReturn: argc v: (self arg: argc i: 0)]. [269] -> [(Lisp at: ''prof-nodes'') = 0 ifTrue: [^0]. ^self primReturn: argc v: (self profDataArray)]. [270] -> [^self primReturn: argc v: (self stBool: (Lisp at: ''prof-on''))]} otherwise: [^(Lisp at: ''prim-unknown'')]
  ]
  "fait de l''invariant inv-no-profiler (17-invariants) : 1, plié par SysCompiler tant qu''il tient"
  SysRtStats class >> invNoProfiler [ <inline> <invariant: ''inv-no-profiler''> ^Lisp at: ''inv-no-profiler'' ]
  "rompt l''invariant k (0 : inv-no-profiler, 1 : inv-no-stepping), seul écrivain des deux faits ;
   RuntimeInvariant>>break: recompile ensuite leurs dépendants"
  SysRtStats class >> invariantBreak: k [
    <lisp: ''invariant-break!''>
    k = 0 ifTrue: [Lisp at: ''inv-no-profiler'' put: 0] ifFalse: [Lisp at: ''inv-no-stepping'' put: 0].
    ^0
  ]

]' ]
  "59-fuzz.lisp : couverture du fuzz (fuzz-st-cov-on! ajoutée à l'étape 10b, #310)"
  SysRuntime class >> fuzzSource [ ^'SysModule subclass: SysRtFuzz [
  SysRtFuzz class >> fuzzOpH [
    <lisp: ''fuzz-op-h''>
    | a k fn |
    a := ((Lisp at: ''ip-code'') as: ''Word'') + ((Lisp at: ''ip-pc'') - 1).
    k := 0.
    k := (a bitXor: ((Lisp at: ''fuzz-prev'') << 1)) bitAnd: 65535.
    (Memory u8At: (Lisp at: ''fuzz-map'') + k) < 255 ifTrue: [Memory u8At: (Lisp at: ''fuzz-map'') + k put: (Memory u8At: (Lisp at: ''fuzz-map'') + k) + 1].
    Lisp at: ''fuzz-prev'' put: a.
    fn := Memory at: (Lisp at: ''fuzz-saved'') + ((Memory u8At: a) * 8).
    ^fn value
  ]
  SysRtFuzz class >> isImm: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^o bitAnd: 3
  ]
  SysRtFuzz class >> oopFmt: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(Memory at: o + 16) bitAnd: 3
  ]
  SysRtFuzz class >> oopAt: o i: i [
    <inline>
    <arg: #o type: ''Oop''>
    <returns: ''Oop''>
    ^(Memory at: o + ((i + 3) * 8)) as: ''Oop''
  ]
  SysRtFuzz class >> stBool: b [
    <inline>
    <returns: ''Oop''>
    ^b ifTrue: [Lisp at: ''st-true''] ifFalse: [Lisp at: ''st-false'']
  ]
  SysRtFuzz class >> isPtr: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(o bitAnd: 3) not
  ]
  SysRtFuzz class >> isInt: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^o bitAnd: 1
  ]
  SysRtFuzz class >> oopByteAt: o i: i [
    <inline>
    <arg: #o type: ''Oop''>
    ^Memory u8At: (o + 24) + i
  ]
  SysRtFuzz class >> ctxAtPut: o i: i v: v [
    <inline>
    <barrier>
    <arg: #o type: ''Oop''>
    <arg: #v type: ''Oop''>
    ^Memory at: o + ((i + 3) * 8) put: v
  ]
  SysRtFuzz class >> max: a b: b [
    <inline>
    ^a > b ifTrue: [a] ifFalse: [b]
  ]
  SysRtFuzz class >> intVal: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^o >> 1
  ]
  SysRtFuzz class >> arg: argc i: i [
    <inline>
    <returns: ''Oop''>
    ^self oopAt: (Lisp at: ''ip-ctx'') i: (self argSlot: argc i: i)
  ]
  SysRtFuzz class >> argSlot: argc i: i [
    <inline>
    ^(Lisp at: ''ip-sp'') - ((argc - i) + 1)
  ]
  SysRtFuzz class >> push: v [
    <arg: #v type: ''Oop''>
    self ctxAtPut: (Lisp at: ''ip-ctx'') i: (Lisp at: ''ip-sp'') v: v.
    Lisp at: ''ip-sp'' put: (Lisp at: ''ip-sp'') + 1
  ]
  SysRtFuzz class >> oopSize: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(Memory at: o + 16) >> 8
  ]
  SysRtFuzz class >> min: a b: b [
    <inline>
    ^a < b ifTrue: [a] ifFalse: [b]
  ]
  SysRtFuzz class >> isFloat: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(o bitAnd: 7) = 2
  ]
  SysRtFuzz class >> oopClass: o [
    <inline>
    <arg: #o type: ''Oop''>
    <returns: ''Oop''>
    ^(o bitAnd: 3) = 0 ifTrue: [(Memory at: o) as: ''Oop''] ifFalse: [(o bitAnd: 1) = 1 ifTrue: [Lisp at: ''cls-smallint''] ifFalse: [Lisp at: ''cls-smallfloat'']]
  ]
  SysRtFuzz class >> oopByteAtPut: o i: i v: v [
    <inline>
    <arg: #o type: ''Oop''>
    ^Memory u8At: (o + 24) + i put: v
  ]
  SysRtFuzz class >> stInt: n [
    <inline>
    <returns: ''Oop''>
    ^((n << 1) bitOr: 1) as: ''Oop''
  ]
  SysRtFuzz class >> primReturn: argc v: v [
    <inline>
    <arg: #v type: ''Oop''>
    Lisp at: ''ip-sp'' put: (Lisp at: ''ip-sp'') - (argc + 1).
    self push: v.
    ^1
  ]
  SysRtFuzz class >> fuzzStCovOn [
    <lisp: ''fuzz-st-cov-on!''>
    <var: #o type: ''Oop''>
    | i o |
    (Lisp at: ''fuzz-map'') = 0 ifTrue: [i := 0. o := (0) as: ''Oop''. Lisp at: ''fuzz-map'' put: (SysRtBase xmalloc: 65536). Lisp at: ''fuzz-saved'' put: (SysRtBase xmalloc: 2048). Memory copyTo: (Lisp at: ''fuzz-saved'') from: (Lisp at: ''op-table'') count: 2048. [i < 256] whileTrue: [Memory at: (Lisp at: ''op-table'') + (i * 8) put: #fuzzOpH. i := i + 1]. Lisp call: ''op-hook!''. Lisp call: ''stjit-configure!'' with: 1. o := (Lisp call: ''heap-first'') as: ''Oop''. [o ~= 0] whileTrue: [((self isPtr: o) and: [((self oopClass: o) = (Lisp at: ''cls-method'')) and: [(self oopSize: o) > self mJit]]) ifTrue: [self oopAtPut: o i: self mJit v: (Lisp at: ''st-nil'')]. o := (Lisp call: ''heap-after'' with: o) as: ''Oop'']. Lisp call: ''ctx-cache!''].
    ^(Lisp at: ''fuzz-map'')
  ]
  SysRtFuzz class >> oopAtPut: o i: i v: v [
    <inline>
    <barrier>
    <arg: #o type: ''Oop''>
    <arg: #v type: ''Oop''>
    | p |
    p := o + (24 + (8 * i)).
    Memory at: p put: v.
    ^Lisp call: ''wb-at!'' with: o with: p with: v
  ]
  SysRtFuzz class >> mJit [ <constant> ^11 ]

]' ]
  "88-image.lisp : import des images préservées"
  SysRuntime class >> imageSource [ ^'SysModule subclass: SysRtImage [
  SysRtImage class >> isImageWordIn: s w: w [
    <lisp: ''image-word-in?''>
    | i r atStart |
    i := 0.
    r := 0.
    atStart := 1.
    [r = 0 and: [Memory u8At: s + i]] whileTrue: [(atStart and: [self isImageWordAt: s + i w: w]) ifTrue: [r := 1]. atStart := (Memory u8At: s + i) = 32. i := i + 1].
    ^r
  ]
  SysRtImage class >> isImageWordAt: p w: w [
    <lisp: ''image-word-at?''>
    | j |
    j := 0.
    [(Memory u8At: w + j) and: [(Memory u8At: p + j) = (Memory u8At: w + j)]] whileTrue: [j := j + 1].
    ^(Memory u8At: w + j) = 0 and: [(Memory u8At: p + j) = 0 or: [(Memory u8At: p + j) = 32]]
  ]
  SysRtImage class >> imageWord: b s: s k: k [
    <lisp: ''image-word!''>
    | i n |
    SysRtBase sbReset: b.
    i := 0.
    n := 0.
    [(Memory u8At: s + i) and: [n <= k]] whileTrue: [(Memory u8At: s + i) = 32 ifTrue: [n := n + 1] ifFalse: [n = k ifTrue: [SysRtBase sbPutc: b c: (Memory u8At: s + i)]]. i := i + 1].
    SysRtBase sbPutc: b c: 0.
    ^b
  ]
  SysRtImage class >> imageWords: s [
    <lisp: ''image-words''>
    | i n |
    i := 0.
    n := 1.
    [Memory u8At: s + i] whileTrue: [(Memory u8At: s + i) = 32 ifTrue: [n := n + 1]. i := i + 1].
    ^n
  ]
  SysRtImage class >> imageContractClass: b name: name c: c [
    <lisp: ''image-contract-class!''>
    <arg: #c type: ''Oop''>
    | iv i |
    SysRtBase sbPuts: b s: ''class ''.
    SysRtBase sbPuts: b s: name.
    (c = 0 or: [((self isPtr: c) not) or: [(c = (Lisp at: ''st-nil'')) or: [(Lisp call: ''class-obj?'' with: c) not]]]) ifTrue: [SysRtBase sbPuts: b s: '' absent''] ifFalse: [iv := self oopAt: c i: self clsIvars. i := 0. SysRtBase sbPutc: b c: 32. SysRtBase sbInt: b n: (Lisp call: ''class-fmt'' with: c). SysRtBase sbPutc: b c: 32. SysRtBase sbInt: b n: (Lisp call: ''class-fixed'' with: c). ((self isPtr: iv) and: [iv ~= (Lisp at: ''st-nil'')]) ifTrue: [[i < (self oopSize: iv)] whileTrue: [SysRtBase sbPutc: b c: 32. (self isPtr: (self oopAt: iv i: i)) ifTrue: [Lisp call: ''sb-oop!'' with: b with: (self oopAt: iv i: i)] ifFalse: [SysRtBase sbPutc: b c: 63]. i := i + 1]]].
    ^SysRtBase sbPutc: b c: 10
  ]
  SysRtImage class >> imageContractInto: b [
    <lisp: ''image-contract-into!''>
    | w i |
    (Lisp at: ''image-contract-sb'') = 0 ifTrue: [Lisp at: ''image-contract-sb'' put: (SysRtBase sbNew)].
    w := (Lisp at: ''image-contract-sb'').
    i := 0.
    SysRtBase sbPuts: b s: ''contract ''.
    SysRtBase sbInt: b n: (Lisp at: ''image-contract-version'').
    SysRtBase sbPutc: b c: 10.
    SysRtBase sbPuts: b s: ''word 8 little-endian
''.
    SysRtBase sbPuts: b s: ''header class 0 oid 8 meta 16 fields 24
''.
    SysRtBase sbPuts: b s: ''meta size-shift 8 format-mask 3 used 4 frozen 8 mark 16 replaced 32 watched 64 escaped-or-vatcode 128
''.
    SysRtBase sbPuts: b s: ''immediate smallinteger mask 1 tag 1 shift 1
''.
    SysRtBase sbPuts: b s: ''immediate smallfloat mask 7 tag 2 spur64
''.
    SysRtBase sbPuts: b s: ''format pointers ''.
    SysRtBase sbInt: b n: self fmtPtr.
    SysRtBase sbPutc: b c: 10.
    SysRtBase sbPuts: b s: ''format bytes ''.
    SysRtBase sbInt: b n: self fmtBytes.
    SysRtBase sbPutc: b c: 10.
    SysRtBase sbPuts: b s: ''format words ''.
    SysRtBase sbInt: b n: self fmtWords.
    SysRtBase sbPutc: b c: 10.
    SysRtBase sbPuts: b s: ''format free 3
''.
    SysRtBase sbPuts: b s: ''methods open-addressing pairs selector-method hash oid*2654435769>>3 nil-empty
''.
    SysRtBase sbPuts: b s: ''quick self ''.
    SysRtBase sbInt: b n: self quickSelf.
    SysRtBase sbPuts: b s: '' getter ''.
    SysRtBase sbInt: b n: self quickGetter.
    SysRtBase sbPuts: b s: '' setter ''.
    SysRtBase sbInt: b n: self quickSetter.
    SysRtBase sbPuts: b s: '' const ''.
    SysRtBase sbInt: b n: self quickConst.
    SysRtBase sbPutc: b c: 10.
    SysRtBase sbPuts: b s: ''hash string djb2 30
''.
    SysRtBase sbPuts: b s: ''class-slots ''.
    SysRtBase sbInt: b n: self clsSlots.
    SysRtBase sbPutc: b c: 10.
    SysRtBase sbPuts: b s: ''class-field superclass ''.
    SysRtBase sbInt: b n: self clsSuper.
    SysRtBase sbPutc: b c: 10.
    SysRtBase sbPuts: b s: ''class-field methods ''.
    SysRtBase sbInt: b n: self clsMethods.
    SysRtBase sbPutc: b c: 10.
    SysRtBase sbPuts: b s: ''class-field format ''.
    SysRtBase sbInt: b n: self clsFormat.
    SysRtBase sbPutc: b c: 10.
    SysRtBase sbPuts: b s: ''class-field fixed ''.
    SysRtBase sbInt: b n: self clsFixed.
    SysRtBase sbPutc: b c: 10.
    SysRtBase sbPuts: b s: ''class-field name ''.
    SysRtBase sbInt: b n: self clsName.
    SysRtBase sbPutc: b c: 10.
    SysRtBase sbPuts: b s: ''class-field this ''.
    SysRtBase sbInt: b n: self clsThis.
    SysRtBase sbPutc: b c: 10.
    SysRtBase sbPuts: b s: ''class-field ivars ''.
    SysRtBase sbInt: b n: self clsIvars.
    SysRtBase sbPutc: b c: 10.
    SysRtBase sbPuts: b s: ''class-field cvars ''.
    SysRtBase sbInt: b n: self clsCvars.
    SysRtBase sbPutc: b c: 10.
    SysRtBase sbPuts: b s: ''class-field mcount ''.
    SysRtBase sbInt: b n: self clsMcount.
    SysRtBase sbPutc: b c: 10.
    SysRtBase sbPuts: b s: ''method-slots ''.
    SysRtBase sbInt: b n: self mSize.
    SysRtBase sbPutc: b c: 10.
    i := 0.
    [i < (self imageWords: (Lisp at: ''image-contract-classes''))] whileTrue: [self imageWord: w s: (Lisp at: ''image-contract-classes'') k: i. self imageContractClass: b name: (SysRtBase sbStr: w) c: (Lisp call: ''find-class'' with: (SysRtBase sbStr: w)). i := i + 1].
    i := 0.
    [i < (self imageWords: (Lisp at: ''image-root-names''))] whileTrue: [self imageWord: w s: (Lisp at: ''image-root-names'') k: i. SysRtBase sbPuts: b s: ''root ''. SysRtBase sbInt: b n: i. SysRtBase sbPutc: b c: 32. SysRtBase sbPuts: b s: (SysRtBase sbStr: w). (self isImageWordIn: (Lisp at: ''image-transient-roots'') w: (SysRtBase sbStr: w)) ifTrue: [SysRtBase sbPuts: b s: '' transient'']. (self isImageWordIn: (Lisp at: ''image-required-roots'') w: (SysRtBase sbStr: w)) ifTrue: [SysRtBase sbPuts: b s: '' required'']. SysRtBase sbPutc: b c: 10. i := i + 1].
    i := 0.
    [i < self opCount] whileTrue: [SysRtBase sbPuts: b s: ''opcode ''. SysRtBase sbInt: b n: i. SysRtBase sbPutc: b c: 32. SysRtBase sbPuts: b s: (Lisp call: ''op-name'' with: i). SysRtBase sbPutc: b c: 32. SysRtBase sbInt: b n: (Lisp call: ''op-kind'' with: i). SysRtBase sbPutc: b c: 10. i := i + 1].
    i := 0.
    [i < (Memory at: (Lisp at: ''arith-ops'') + 8)] whileTrue: [SysRtBase sbPuts: b s: ''arith ''. SysRtBase sbInt: b n: i. SysRtBase sbPutc: b c: 32. SysRtBase sbPuts: b s: (SysRtBase vecGet: (Lisp at: ''arith-ops'') i: i). SysRtBase sbPutc: b c: 10. i := i + 1].
    i := 0.
    [i < (Memory at: (Lisp at: ''special-sels'') + 8)] whileTrue: [SysRtBase sbPuts: b s: ''special ''. SysRtBase sbInt: b n: i. SysRtBase sbPutc: b c: 32. SysRtBase sbPuts: b s: (SysRtBase vecGet: (Lisp at: ''special-sels'') i: i). SysRtBase sbPutc: b c: 10. i := i + 1].
    i := 1.
    [i < self primTableSize] whileTrue: [(Lisp call: ''prim-name-of'' with: i) ifTrue: [SysRtBase sbPuts: b s: ''primitive ''. SysRtBase sbInt: b n: i. SysRtBase sbPutc: b c: 32. SysRtBase sbPuts: b s: (Lisp call: ''prim-name-of'' with: i). SysRtBase sbPutc: b c: 32. SysRtBase sbInt: b n: (Lisp call: ''prim-genre-of'' with: i). (Lisp call: ''prim-fast?'' with: i) ifTrue: [SysRtBase sbPuts: b s: '' fast'']. SysRtBase sbPutc: b c: 10]. i := i + 1].
    i := 0.
    [(Lisp at: ''prim-retired'') ~= 0 and: [i < (Memory at: (Lisp at: ''prim-retired'') + 8)]] whileTrue: [SysRtBase sbPuts: b s: ''retired ''. SysRtBase sbInt: b n: (SysRtBase vecGet: (Lisp at: ''prim-retired'') i: i). SysRtBase sbPutc: b c: 32. SysRtBase sbPuts: b s: (SysRtBase vecGet: (Lisp at: ''prim-retired'') i: i + 1). SysRtBase sbPutc: b c: 10. i := i + 2].
    ^b
  ]
  SysRtImage class >> imageBit: off [
    <lisp: ''image-bit!''>
    | k |
    k := off >> 3.
    ^Memory u8At: (Lisp at: ''image-bits'') + (k >> 3) put: ((Memory u8At: (Lisp at: ''image-bits'') + (k >> 3)) bitOr: (1 << (k bitAnd: 7)))
  ]
  SysRtImage class >> isImageStart: off [
    <lisp: ''image-start?''>
    | k |
    k := off >> 3.
    ^(Memory u8At: (Lisp at: ''image-bits'') + (k >> 3)) bitAnd: (1 << (k bitAnd: 7))
  ]
  SysRtImage class >> isImagePtrOk: w n: n [
    <lisp: ''image-ptr-ok?''>
    ^(w bitAnd: 7) = 0 and: [(w >= (Lisp at: ''image-base'')) and: [((w - (Lisp at: ''image-base'')) < n) and: [self isImageStart: w - (Lisp at: ''image-base'')]]]
  ]
  SysRtImage class >> isImageValueOk: w n: n [
    <lisp: ''image-value-ok?''>
    ^(w bitAnd: 1) or: [((w bitAnd: 7) = 2) or: [self isImagePtrOk: w n: n]]
  ]
  SysRtImage class >> imageScan: p n: n [
    <lisp: ''image-scan!''>
    <arg: #p type: ''Oop''>
    | off count ok meta fmt size next |
    off := 0.
    count := 0.
    ok := 1.
    [ok and: [off < n]] whileTrue: [(off + 24) > n ifTrue: [ok := 0] ifFalse: [meta := Memory at: (p + off) + 16. fmt := meta bitAnd: 3. size := meta >>> 8. (fmt = 3 or: [(meta bitAnd: 112) or: [size > n]]) ifTrue: [ok := 0] ifFalse: [next := (off + 24) + (8 * (Lisp call: ''data-words'' with: fmt with: size)). next > n ifTrue: [ok := 0] ifFalse: [self imageBit: off. count := count + 1. off := next]]]].
    ok ifTrue: [^count].
    ^-1
  ]
  SysRtImage class >> isImageCheckRefs: p n: n [
    <lisp: ''image-check-refs?''>
    <arg: #p type: ''Oop''>
    | off ok meta fmt size i |
    off := 0.
    ok := 1.
    [ok and: [off < n]] whileTrue: [meta := Memory at: (p + off) + 16. fmt := meta bitAnd: 3. size := meta >>> 8. i := 0. (self isImagePtrOk: (Memory at: p + off) n: n) not ifTrue: [ok := 0]. fmt = self fmtPtr ifTrue: [[ok and: [i < size]] whileTrue: [(self isImageValueOk: (Memory at: ((p + off) + 24) + (8 * i)) n: n) not ifTrue: [ok := 0]. i := i + 1]]. off := (off + 24) + (8 * (Lisp call: ''data-words'' with: fmt with: size))].
    ^ok
  ]
  SysRtImage class >> imageGlobalAddr: name [
    <lisp: ''image-global-addr''>
    | i a |
    i := 0.
    a := 0.
    [a = 0 and: [i < (Memory at: (Lisp at: ''dbg-globals'') + 8)]] whileTrue: [(SysRtBase strcmp: (Memory at: (SysRtBase vecGet: (Lisp at: ''dbg-globals'') i: i) + 0) b: name) = 0 ifTrue: [a := Memory at: (SysRtBase vecGet: (Lisp at: ''dbg-globals'') i: i) + 8]. i := i + 1].
    ^a
  ]
  SysRtImage class >> isImageRootsOk: r n: n [
    <lisp: ''image-roots-ok?''>
    <arg: #r type: ''Oop''>
    | i ok w |
    (Lisp at: ''image-root-sb'') = 0 ifTrue: [Lisp at: ''image-root-sb'' put: (SysRtBase sbNew)].
    i := 0.
    ok := (self oopSize: r) = (8 * (self imageWords: (Lisp at: ''image-root-names''))).
    [ok and: [i < (self imageWords: (Lisp at: ''image-root-names''))]] whileTrue: [w := Memory at: (r + 24) + (8 * i). self imageWord: (Lisp at: ''image-root-sb'') s: (Lisp at: ''image-root-names'') k: i. w = 0 ifTrue: [(self isImageWordIn: (Lisp at: ''image-required-roots'') w: (SysRtBase sbStr: (Lisp at: ''image-root-sb''))) ifTrue: [ok := 0]] ifFalse: [(self isImagePtrOk: w n: n) not ifTrue: [ok := 0]]. (self imageGlobalAddr: (SysRtBase sbStr: (Lisp at: ''image-root-sb''))) = 0 ifTrue: [ok := 0]. i := i + 1].
    ^ok
  ]
  SysRtImage class >> isImageWeakOk: w n: n [
    <lisp: ''image-weak-ok?''>
    <arg: #w type: ''Oop''>
    | i ok k v |
    i := 0.
    ok := ((self oopSize: w) bitAnd: 15) = 0.
    [ok and: [i < (self oopSize: w)]] whileTrue: [k := Memory at: (w + 24) + i. v := Memory at: (w + 32) + i. (k < 0 or: [(k >= 16777216) or: [v ~= 0 and: [(self isImageValueOk: v n: n) not]]]) ifTrue: [ok := 0]. i := i + 16].
    ^ok
  ]
  SysRtImage class >> imageRootWord: r name: name [
    <lisp: ''image-root-word''>
    <arg: #r type: ''Oop''>
    | i k |
    i := 0.
    k := -1.
    [k < 0 and: [i < (self imageWords: (Lisp at: ''image-root-names''))]] whileTrue: [self imageWord: (Lisp at: ''image-root-sb'') s: (Lisp at: ''image-root-names'') k: i. (SysRtBase strcmp: (SysRtBase sbStr: (Lisp at: ''image-root-sb'')) b: name) = 0 ifTrue: [k := i]. i := i + 1].
    ^Memory at: (r + 24) + (8 * k)
  ]
  SysRtImage class >> imageReloc: w p: p [
    <lisp: ''image-reloc''>
    <arg: #p type: ''Oop''>
    <returns: ''Oop''>
    (w ~= 0 and: [(w bitAnd: 7) = 0]) ifTrue: [^w + (p - (Lisp at: ''image-base''))].
    ^(w) as: ''Oop''
  ]
  SysRtImage class >> imageRelocate: p n: n mcls: mcls nilv: nilv [
    <lisp: ''image-relocate!''>
    <arg: #p type: ''Oop''>
    <arg: #nilv type: ''Oop''>
    <arg: #mcls type: ''Oop''>
    | off maxoid o meta fmt size i |
    off := 0.
    maxoid := 0.
    [off < n] whileTrue: [o := p + off. meta := Memory at: (p + off) + 16. fmt := meta bitAnd: 3. size := meta >>> 8. i := 0. Memory at: o put: ((self imageReloc: (Memory at: o) p: p) as: ''Word''). (Memory at: o + 8) > maxoid ifTrue: [maxoid := Memory at: o + 8]. fmt = self fmtPtr ifTrue: [[i < size] whileTrue: [Memory at: (o + 24) + (8 * i) put: ((self imageReloc: (Memory at: (o + 24) + (8 * i)) p: p) as: ''Word''). i := i + 1]]. ((Memory at: o) = mcls and: [(fmt = self fmtPtr) and: [size > self mJit]]) ifTrue: [Memory at: (o + 24) + (8 * self mJit) put: (nilv as: ''Word'')]. off := (off + 24) + (8 * (Lisp call: ''data-words'' with: fmt with: size))].
    ^maxoid
  ]
  SysRtImage class >> imageSetRoots: r p: p [
    <lisp: ''image-set-roots!''>
    <arg: #r type: ''Oop''>
    <arg: #p type: ''Oop''>
    | i |
    i := 0.
    [i < (self imageWords: (Lisp at: ''image-root-names''))] whileTrue: [self imageWord: (Lisp at: ''image-root-sb'') s: (Lisp at: ''image-root-names'') k: i. (self isImageWordIn: (Lisp at: ''image-transient-roots'') w: (SysRtBase sbStr: (Lisp at: ''image-root-sb''))) not ifTrue: [Memory at: (self imageGlobalAddr: (SysRtBase sbStr: (Lisp at: ''image-root-sb''))) put: ((self imageReloc: (Memory at: (r + 24) + (8 * i)) p: p) as: ''Word'')]. i := i + 1]
  ]
  SysRtImage class >> imageRebuildTables: p n: n [
    <lisp: ''image-rebuild-tables!''>
    <var: #o type: ''Oop''>
    <arg: #p type: ''Oop''>
    | off o name i pr |
    Lisp at: ''sym-table'' put: (SysRtBase hashNew: 1).
    off := 0.
    [off < n] whileTrue: [o := p + off. ((Memory at: o) = (Lisp at: ''cls-symbol'') and: [(self oopFmt: o) = self fmtBytes]) ifTrue: [SysRtBase hashPut: (Lisp at: ''sym-table'') k: (SysRtBase strdup: (Lisp call: ''oop-cstr'' with: o)) v: o]. off := off + ((Lisp call: ''heap-next'' with: o) - (o as: ''Word''))].
    Lisp at: ''glob-index'' put: (SysRtBase hashNew: 1).
    Lisp at: ''glob-names'' put: (SysRtBase vecNew).
    Lisp at: ''glob-count'' put: 0.
    [(Lisp at: ''glob-count'') < (self oopSize: (Lisp at: ''st-globals'')) and: [(self isPtr: (self oopAt: (Lisp at: ''st-globals'') i: (Lisp at: ''glob-count''))) and: [(self oopAt: (Lisp at: ''st-globals'') i: (Lisp at: ''glob-count'')) ~= (Lisp at: ''st-nil'')]]] whileTrue: [name := Lisp call: ''oop-cstr'' with: (self oopAt: (self oopAt: (Lisp at: ''st-globals'') i: (Lisp at: ''glob-count'')) i: 0). Lisp at: ''glob-count'' put: (Lisp at: ''glob-count'') + 1. SysRtBase hashPut: (Lisp at: ''glob-index'') k: (SysRtBase strdup: name) v: (Lisp at: ''glob-count''). SysRtBase vecPush: (Lisp at: ''glob-names'') x: (SysRtBase strdup: name)].
    Lisp at: ''st-ready-n'' put: 0.
    (Lisp at: ''st-ready'') ifTrue: [[(Lisp at: ''st-ready-n'') < (self oopSize: (Lisp at: ''st-ready'')) and: [(self oopAt: (Lisp at: ''st-ready'') i: (Lisp at: ''st-ready-n'')) ~= (Lisp at: ''st-nil'')]] whileTrue: [Lisp at: ''st-ready-n'' put: (Lisp at: ''st-ready-n'') + 1]].
    (Lisp at: ''st-procs'') ifTrue: [i := 0. [i < (self oopSize: (Lisp at: ''st-procs''))] whileTrue: [pr := self oopAt: (Lisp at: ''st-procs'') i: i. ((self isPtr: pr) and: [(pr ~= (Lisp at: ''st-nil'')) and: [(self isInt: (self oopAt: pr i: 2)) and: [(Lisp call: ''proc-state'' with: pr) >= 5]]]) ifTrue: [Lisp call: ''oop-at-put!'' with: (Lisp at: ''st-procs'') with: i with: (Lisp at: ''st-nil'')]. i := i + 1]. ^0].
    ^0
  ]
  SysRtImage class >> imageSetWeak: w p: p [
    <lisp: ''image-set-weak!''>
    <arg: #w type: ''Oop''>
    <arg: #p type: ''Oop''>
    | i k v i2 |
    Lisp at: ''weak-cells'' put: (SysRtBase vecNew).
    Lisp at: ''weak-free'' put: (SysRtBase vecNew).
    i := 0.
    [i < (self oopSize: w)] whileTrue: [k := Memory at: (w + 24) + i. v := Memory at: (w + 32) + i. [(Memory at: (Lisp at: ''weak-cells'') + 8) <= k] whileTrue: [SysRtBase vecPush: (Lisp at: ''weak-cells'') x: 0]. SysRtBase vecSet: (Lisp at: ''weak-cells'') i: k x: (v = 0 ifTrue: [(Lisp at: ''st-nil'')] ifFalse: [self imageReloc: v p: p]). i := i + 16].
    i2 := 0.
    [i2 < (Memory at: (Lisp at: ''weak-cells'') + 8)] whileTrue: [(SysRtBase vecGet: (Lisp at: ''weak-cells'') i: i2) = 0 ifTrue: [SysRtBase vecPush: (Lisp at: ''weak-free'') x: i2]. i2 := i2 + 1]
  ]
  SysRtImage class >> imageInstallPrim: argc [
    <lisp: ''image-install-prim!''>
    | b r w s p n src maxoid |
    (self arg: argc i: 4) = (Lisp at: ''st-nil'') ifTrue: [^self primReturn: argc v: (self stBool: (self isImageAcceptable: (self arg: argc i: 1) r: (self arg: argc i: 2) w: (self arg: argc i: 3)))].
    Lisp call: ''gc!''.
    b := self arg: argc i: 1.
    r := self arg: argc i: 2.
    w := self arg: argc i: 3.
    s := self arg: argc i: 4.
    ((Lisp call: ''bytes-obj?'' with: s) and: [(self isImageAcceptable: b r: r w: w) and: [((self isYoung: b) not) and: [(Lisp call: ''frozen?'' with: b) not]]]) not ifTrue: [^0].
    p := b + 24.
    n := self oopSize: b.
    src := SysRtBase strdup: (Lisp call: ''oop-cstr'' with: s).
    self primReturn: argc v: (Lisp at: ''st-nil'').
    Lisp call: ''opt-before-image!''.
    maxoid := self imageRelocate: p n: n mcls: (self imageReloc: (self imageRootWord: r name: ''cls-method'') p: p) nilv: (self imageReloc: (self imageRootWord: r name: ''st-nil'') p: p).
    Memory at: b + 16 put: self fmtBytes.
    self imageSetRoots: r p: p.
    self imageSetWeak: w p: p.
    maxoid >= (Lisp at: ''next-oid'') ifTrue: [Lisp at: ''next-oid'' put: maxoid + 1].
    self imageRebuildTables: p n: n.
    Lisp at: ''st-result'' put: (Lisp at: ''st-nil'').
    Lisp at: ''step-proc'' put: 0.
    Lisp at: ''step-ctx'' put: 0.
    Lisp at: ''step-home'' put: 0.
    Lisp at: ''step-target'' put: 0.
    Lisp at: ''step-last'' put: 0.
    Lisp at: ''step-block'' put: 0.
    Lisp at: ''step-stop-ctx'' put: 0.
    Lisp at: ''st-sys-early'' put: 0.
    Lisp at: ''st-dirty'' put: 0.
    Lisp at: ''st-dirty-count'' put: 0.
    Lisp at: ''st-dirty-overflow'' put: 0.
    Lisp at: ''opt-map-class'' put: 0.
    Lisp call: ''opt-after-import!''.
    Lisp at: ''proxy-sels'' put: 0.
    Lisp call: ''class-gen-bump!''.
    Lisp call: ''mc-flush!''.
    Lisp call: ''rs-remember-contexts!''.
    self imageStart: src.
    SysRtBase free: src.
    ^1
  ]
  SysRtImage class >> isImageAcceptable: b r: r w: w [
    <lisp: ''image-acceptable?''>
    <arg: #w type: ''Oop''>
    <arg: #r type: ''Oop''>
    <arg: #b type: ''Oop''>
    | p n ok |
    ((Lisp call: ''bytes-obj?'' with: b) and: [(Lisp call: ''bytes-obj?'' with: r) and: [(Lisp call: ''bytes-obj?'' with: w) and: [(((self oopSize: b) bitAnd: 7) = 0) and: [(self oopSize: b) > 0]]]]) not ifTrue: [^0].
    p := b + 24.
    n := self oopSize: b.
    ok := 0.
    Lisp at: ''image-bits'' put: (SysRtBase xmalloc: 8 + (n >> 6)).
    ok := (self imageScan: p n: n) > 0 and: [(self isImageCheckRefs: p n: n) and: [(self isImageRootsOk: r n: n) and: [self isImageWeakOk: w n: n]]].
    SysRtBase free: (Lisp at: ''image-bits'').
    Lisp at: ''image-bits'' put: 0.
    ^ok
  ]
  SysRtImage class >> imageStart: src [
    <lisp: ''image-start!''>
    | asm cls m ctx i |
    Lisp at: ''ip-proc'' put: 0.
    Lisp at: ''ip-ctx'' put: 0.
    Lisp at: ''prim-method'' put: 0.
    "racines des run! imbriqués en cours (appelant d''une méthode de la prim 242 : programme chargé par
     le compilateur Smalltalk, résultat d''un run! englobant) : de l''ancien monde, remises à nil sans
     changer la pile ; sinon l''ancien monde restait vivant (ST_GC_VERIFY, 85-optimizerwarm)"
    i := 0.
    [i < (Memory at: (Lisp at: ''st-roots'') + 8)] whileTrue: [SysRtBase vecSet: (Lisp at: ''st-roots'') i: i x: (Lisp at: ''st-nil''). i := i + 1].
    Lisp call: ''gc!''.
    Lisp call: ''gc-ensure!'' with: 65536 + (2 * (SysRtBase strlen: src)).
    Lisp at: ''run-epoch'' put: (Lisp at: ''run-epoch'') + 1.
    Lisp call: ''sched-ensure-main!''.
    asm := Lisp call: ''asm-new'' with: 0 with: 0.
    cls := Lisp call: ''global-find'' with: ''ImageLoader''.
    Lisp call: ''asm-reserve!'' with: asm with: 4.
    Lisp call: ''asm-op!'' with: asm with: self opSend with: (Lisp call: ''asm-lit!'' with: asm with: (Lisp call: ''st-symbol'' with: ''installed:'')) with: 1.
    Lisp call: ''asm-op!'' with: asm with: self opReturnTop with: 0 with: 0.
    m := Lisp call: ''asm-finish!'' with: asm with: (Lisp at: ''st-nil'') with: (Lisp at: ''cls-object'').
    ctx := Lisp call: ''new-context'' with: m with: (Lisp at: ''st-nil'') with: (Lisp at: ''st-nil'') with: (Lisp at: ''st-nil'').
    Lisp at: ''ip-ctx'' put: ctx.
    Lisp call: ''ctx-cache!''.
    Lisp at: ''ip-pc'' put: 0.
    Lisp at: ''ip-sp'' put: self cFixed.
    self push: (cls ifTrue: [self oopAt: cls i: 1] ifFalse: [(Lisp at: ''st-nil'')]).
    self push: (Lisp call: ''st-string'' with: src).
    ^Lisp call: ''st-irq-unmask!''
  ]
  SysRtImage class >> isImm: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^o bitAnd: 3
  ]
  SysRtImage class >> oopFmt: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(Memory at: o + 16) bitAnd: 3
  ]
  SysRtImage class >> oopAt: o i: i [
    <inline>
    <arg: #o type: ''Oop''>
    <returns: ''Oop''>
    ^(Memory at: o + ((i + 3) * 8)) as: ''Oop''
  ]
  SysRtImage class >> stBool: b [
    <inline>
    <returns: ''Oop''>
    ^b ifTrue: [Lisp at: ''st-true''] ifFalse: [Lisp at: ''st-false'']
  ]
  SysRtImage class >> isPtr: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(o bitAnd: 3) not
  ]
  SysRtImage class >> isInt: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^o bitAnd: 1
  ]
  SysRtImage class >> oopByteAt: o i: i [
    <inline>
    <arg: #o type: ''Oop''>
    ^Memory u8At: (o + 24) + i
  ]
  SysRtImage class >> ctxAtPut: o i: i v: v [
    <inline>
    <barrier>
    <arg: #o type: ''Oop''>
    <arg: #v type: ''Oop''>
    ^Memory at: o + ((i + 3) * 8) put: v
  ]
  SysRtImage class >> max: a b: b [
    <inline>
    ^a > b ifTrue: [a] ifFalse: [b]
  ]
  SysRtImage class >> intVal: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^o >> 1
  ]
  SysRtImage class >> arg: argc i: i [
    <inline>
    <returns: ''Oop''>
    ^self oopAt: (Lisp at: ''ip-ctx'') i: (self argSlot: argc i: i)
  ]
  SysRtImage class >> argSlot: argc i: i [
    <inline>
    ^(Lisp at: ''ip-sp'') - ((argc - i) + 1)
  ]
  SysRtImage class >> push: v [
    <arg: #v type: ''Oop''>
    self ctxAtPut: (Lisp at: ''ip-ctx'') i: (Lisp at: ''ip-sp'') v: v.
    Lisp at: ''ip-sp'' put: (Lisp at: ''ip-sp'') + 1
  ]
  SysRtImage class >> oopSize: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(Memory at: o + 16) >> 8
  ]
  SysRtImage class >> min: a b: b [
    <inline>
    ^a < b ifTrue: [a] ifFalse: [b]
  ]
  SysRtImage class >> isFloat: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(o bitAnd: 7) = 2
  ]
  SysRtImage class >> oopClass: o [
    <inline>
    <arg: #o type: ''Oop''>
    <returns: ''Oop''>
    ^(o bitAnd: 3) = 0 ifTrue: [(Memory at: o) as: ''Oop''] ifFalse: [(o bitAnd: 1) = 1 ifTrue: [Lisp at: ''cls-smallint''] ifFalse: [Lisp at: ''cls-smallfloat'']]
  ]
  SysRtImage class >> oopByteAtPut: o i: i v: v [
    <inline>
    <arg: #o type: ''Oop''>
    ^Memory u8At: (o + 24) + i put: v
  ]
  SysRtImage class >> stInt: n [
    <inline>
    <returns: ''Oop''>
    ^((n << 1) bitOr: 1) as: ''Oop''
  ]
  SysRtImage class >> primReturn: argc v: v [
    <inline>
    <arg: #v type: ''Oop''>
    Lisp at: ''ip-sp'' put: (Lisp at: ''ip-sp'') - (argc + 1).
    self push: v.
    ^1
  ]
  SysRtImage class >> primTableSize [ <constant> ^512 ]
  SysRtImage class >> clsSlots [ <constant> ^9 ]
  SysRtImage class >> cFixed [ <constant> ^6 ]
  SysRtImage class >> clsCvars [ <constant> ^7 ]
  SysRtImage class >> mSize [ <constant> ^12 ]
  SysRtImage class >> clsFormat [ <constant> ^2 ]
  SysRtImage class >> clsFixed [ <constant> ^3 ]
  SysRtImage class >> clsIvars [ <constant> ^6 ]
  SysRtImage class >> fmtBytes [ <constant> ^1 ]
  SysRtImage class >> mJit [ <constant> ^11 ]
  SysRtImage class >> opSend [ <constant> ^15 ]
  SysRtImage class >> clsThis [ <constant> ^5 ]
  SysRtImage class >> quickGetter [ <constant> ^-2 ]
  SysRtImage class >> opCount [ <constant> ^34 ]
  SysRtImage class >> fmtWords [ <constant> ^2 ]
  SysRtImage class >> fmtPtr [ <constant> ^0 ]
  SysRtImage class >> quickConst [ <constant> ^-1000000 ]
  SysRtImage class >> clsMethods [ <constant> ^1 ]
  SysRtImage class >> opReturnTop [ <constant> ^17 ]
  SysRtImage class >> quickSelf [ <constant> ^-1 ]
  SysRtImage class >> clsName [ <constant> ^4 ]
  SysRtImage class >> clsSuper [ <constant> ^0 ]
  SysRtImage class >> clsMcount [ <constant> ^8 ]
  SysRtImage class >> quickSetter [ <constant> ^-1000 ]
  SysRtImage class >> sbOop: b o: o [
    <lisp: ''sb-oop!''>
    <arg: #o type: ''Oop''>
    ^SysRtBase sbPutn: b p: o + 24 k: (self oopSize: o)
  ]

  SysRtImage class >> isYoung: v [
    <inline>
    <arg: #v type: ''Oop''>
    ^(v >= (Lisp at: ''nur-lo'')) and: [(v < (Lisp at: ''nur-hi'')) and: [self isPtr: v]]
  ]
]' ]
  "objet du noyau compilé (épique #299, étape 7) : chargé au démarrage à la place des sources du noyau"
  SysRuntime class >> kernelSource [ ^'SysModule subclass: SysRtKernel [
  "objet du noyau compilé (st/boot/kernel.stobj, écrit par KernelObject, 99-xkernelobject.st) : texte
   lu ligne par ligne ; Pos : position de lecture, Src : source du fichier en cours (positions des
   sources des méthodes, 0 si le fichier a changé : méthodes sans source), Unit : son nom (unité des
   catégories), Buf : nom lu (chaîne C), Fresh : un octet par source notée, 1 si l''objet la contient
   telle quelle"
  Fresh := 0.
  Replay := 0.
  Skip := 0.
  After := 0.
  Pos := 0.
  Src := 0.
  Unit := 0.
  Buf := 0.
  FileIndex := 0.
  "le noyau chargé depuis l''objet obj (chaîne C), après les sources notées (kernel-source-note!) :
   -1 si ce n''est pas un objet du noyau (rien n''est fait), 0 si le chargement a échoué, 1 sinon.
   Un fichier dont la source a changé (taille, hachage) ou qui n''est plus noté est chargé tel que
   l''objet le donne, sans les sources de ses méthodes ; chaque source notée que l''objet ne contient
   pas telle quelle est rendue au runtime (kernel-recompile-note!), qui la recompile ensuite par le
   compilateur Smalltalk (le noyau ancien compile le nouveau, épique #299 étape 7b)"
  SysRtKernel class >> load: obj [
    <lisp: ''kernel-object-load!''>
    | ok ks n i |
    ks := Lisp at: ''kernel-sources''.
    ks = 0 ifTrue: [^-1].
    Pos := obj.
    (self isWord: ''stobj'') ifFalse: [^-1].
    self skipWord.
    self readInt = 1 ifFalse: [^-1].
    self skipLine.
    n := (Memory at: ks + 8) quo: 2.
    Buf = 0 ifTrue: [Buf := SysRtBase xmalloc: 65536].
    Fresh := SysRtBase xmalloc: n + 1.
    i := 0.
    [i < n] whileTrue: [Memory u8At: Fresh + i put: 0. i := i + 1].
    ok := 1.
    [ok = 1 and: [(Memory u8At: Pos) ~= 0]] whileTrue: [ok := self item].
    Lisp at: ''load-unit'' put: 0.
    i := 0.
    [ok = 1 and: [i < n]] whileTrue: [
      (Memory u8At: Fresh + i) = 0 ifTrue: [Lisp call: ''kernel-recompile-note!'' with: i].
      i := i + 1].
    SysRtBase free: Fresh.
    Fresh := 0.
    ^ok
  ]
  "après la recompilation des sources changées : les méthodes des fichiers inchangés qui viennent
   après la première d''entre elles (indice k des sources notées) réinstallées depuis l''objet, pour
   qu''une redéfinition d''un fichier suivant (Object>>error: de 80-exception.st sur celle de
   10-object.st) reste celle du noyau ; rien d''autre n''est refait (classes, do-its, variables)"
  SysRtKernel class >> replay: obj after: k [
    <lisp: ''kernel-object-replay!''>
    | ok |
    Pos := obj.
    self skipLine.
    Replay := 1.
    After := k.
    ok := 1.
    [ok = 1 and: [(Memory u8At: Pos) ~= 0]] whileTrue: [ok := self item].
    Replay := 0.
    Lisp at: ''load-unit'' put: 0.
    ^ok
  ]
  "le fichier en cours est-il à réinstaller ? (inchangé, après la première source changée)"
  SysRtKernel class >> active [
    ^Src ~= 0 and: [FileIndex > After]
  ]
  "passe une méthode (et ses blocs) : lignes jusqu''au end de même profondeur"
  SysRtKernel class >> skipMethod [
    | depth |
    depth := 0.
    [(self isWord: ''end'') and: [depth = 1]] whileFalse: [
      (self isWord: ''cm'') ifTrue: [depth := depth + 1].
      (self isWord: ''end'') ifTrue: [depth := depth - 1].
      self skipLine].
    self skipLine.
    ^1
  ]
  "do-it d''un conteneur démarré à vide (demande o : VmWorld>>objectRequest:, 58-vmworld.lisp) : la
   méthode écrite par KernelObject class>>doItObjectOf:, vérifiée et exécutée ; 1 et sa valeur dans
   st-result, 0 si elle n''est pas valide"
  SysRtKernel class >> runDoIt: text [
    <lisp: ''kernel-object-doit!''>
    Buf = 0 ifTrue: [Buf := SysRtBase xmalloc: 65536].
    Pos := text.
    Src := 0.
    Replay := 0.
    Skip := 0.
    ^self doIt
  ]
  "le mot lu est la chaîne C s ; Pos passe le mot"
  SysRtKernel class >> sameName: s [
    | k |
    k := 0.
    [(Memory u8At: Pos + k) > 32 and: [(Memory u8At: Pos + k) = (Memory u8At: s + k)]] whileTrue: [k := k + 1].
    ((Memory u8At: Pos + k) <= 32 and: [(Memory u8At: s + k) = 0]) ifFalse: [^false].
    Pos := Pos + k.
    (Memory u8At: Pos) = 32 ifTrue: [Pos := Pos + 1].
    ^true
  ]
  SysRtKernel class >> item [
    (self isWord: ''file'') ifTrue: [^self file].
    ((self isWord: ''doit'') or: [self isWord: ''eval'']) ifTrue: [
      self skipLine.
      (Replay = 1 or: [Skip = 1]) ifTrue: [^self skipMethod].
      ^self doIt].
    (self isWord: ''composite'') ifTrue: [(Replay = 1 or: [Skip = 1]) ifTrue: [self skipLine. ^1]. ^self composite].
    (self isWord: ''class'') ifTrue: [Skip = 1 ifTrue: [self skipLine. ^self replayClass: 0]. ^self classItem].
    ^self fail: ''kernel object: unknown item''
  ]
  "fichier NOM TAILLE HACHAGE : sa source notée de même nom ; Src à 0 si elle a changé ou manque"
  SysRtKernel class >> file [
    | ks n i size hash |
    self skipWord.
    ks := Lisp at: ''kernel-sources''.
    n := (Memory at: ks + 8) quo: 2.
    i := 0.
    FileIndex := -1.
    [FileIndex < 0 and: [i < n]] whileTrue: [
      (self sameName: (SysRtBase vecGet: ks i: 2 * i)) ifTrue: [FileIndex := i] ifFalse: [i := i + 1]].
    "fichier de l''objet qui n''est pas noté : passé (kernel-object-only : noyau réduit d''un enfant
     neuf), sinon chargé tel quel"
    Skip := (FileIndex < 0 and: [(Lisp at: ''kernel-object-only'') ~= 0]) ifTrue: [1] ifFalse: [0].
    FileIndex < 0
      ifTrue: [Unit := SysRtBase strdup: self readName. Src := 0]
      ifFalse: [
        Unit := SysRtBase vecGet: ks i: 2 * FileIndex.
        Src := SysRtBase vecGet: ks i: 2 * FileIndex + 1].
    size := self readInt.
    hash := self readInt.
    Src = 0 ifFalse: [
      (size = (Memory stringLength: Src)
        and: [hash = ((Memory hash: Src count: (Memory stringLength: Src)) bitAnd: 1073741823)])
          ifTrue: [Replay = 0 ifTrue: [Memory u8At: Fresh + FileIndex put: 1]]
          ifFalse: [Src := 0]].
    Lisp at: ''load-unit'' put: Unit.
    self skipLine.
    ^1
  ]
  SysRtKernel class >> fail: msg [
    Lisp call: ''load-error!'' with: 0 with: msg.
    ^0
  ]
  "do-it : méthode vérifiée, exécutée ; sa valeur dans st-result"
  SysRtKernel class >> doIt [
    | m |
    m := self topMethod.
    (Lisp call: ''method-verify-top!'' with: m with: (self oop: m at: 6)) ifFalse: [^self fail: (Lisp at: ''vf-msg'')].
    Lisp at: ''st-result'' put: (Lisp call: ''st-run-method'' with: m with: (Lisp at: ''st-nil'')).
    ^1
  ]
  SysRtKernel class >> classItem [
    | kind name sup c cat |
    Lisp call: ''gc-ensure!'' with: 65536.
    self skipWord.
    kind := (self isWord: ''define'') ifTrue: [0] ifFalse: [(self isWord: ''extend'') ifTrue: [1] ifFalse: [2]].
    self skipWord.
    name := SysRtBase strdup: self readName.
    sup := Lisp at: ''st-nil''.
    kind = 0 ifTrue: [
      sup := Lisp call: ''find-class'' with: self readName.
      sup = 0 ifTrue: [^self fail: ''unknown superclass'']].
    kind = 0 ifFalse: [self skipWord].
    self readInt.
    cat := 0.
    (self isWord: ''-'') ifFalse: [cat := self readHexName].
    self skipLine.
    Replay = 1 ifTrue: [^self replayClass: name].
    c := Lisp call: ''find-class'' with: name.
    kind = 0
      ifTrue: [(c = 0 or: [(Lisp call: ''class-super'' with: c) ~= sup]) ifTrue: [Lisp call: ''class-define!'' with: name with: sup]]
      ifFalse: [c = 0 ifTrue: [^self fail: ''unknown class'']].
    Lisp call: ''cat-note!'' with: name with: (kind = 0 ifTrue: [cat] ifFalse: [0]) with: Unit.
    [self isWord: ''endclass''] whileFalse: [| r |
      r := self classEntry: name kind: kind.
      r = 1 ifFalse: [^r]].
    self skipLine.
    ^1
  ]
  "en réinstallation : seulement les méthodes, et seulement d''un fichier actif"
  SysRtKernel class >> replayClass: name [
    | side m target |
    [self isWord: ''endclass''] whileFalse: [
      (self isWord: ''method'')
        ifTrue: [
          self skipWord.
          side := self isWord: ''c''.
          self skipLine.
          self active
            ifTrue: [
              m := self topMethod.
              target := Lisp call: ''find-class'' with: name.
              target = 0 ifTrue: [^self fail: ''unknown class''].
              side ifTrue: [target := self oopClass: target].
              (Lisp call: ''method-install!'' with: target with: (self oop: m at: 5) with: m) ifFalse: [^self fail: (Lisp at: ''vf-msg'')]]
            ifFalse: [self skipMethod]]
        ifFalse: [
          (self isWord: ''cvar'') ifTrue: [self skipLine. self skipMethod] ifFalse: [self skipLine]]].
    self skipLine.
    ^1
  ]
  SysRtKernel class >> classEntry: name kind: kind [
    | v side m target cv a |
    (self isWord: ''ivars'') ifTrue: [
      kind = 2 ifTrue: [^self fail: ''class-side instance variables are not supported''].
      self skipWord.
      v := SysRtBase vecNew.
      [(Memory u8At: Pos) > 32] whileTrue: [SysRtBase vecPush: v x: (SysRtBase strdup: self readName)].
      self skipLine.
      (Lisp call: ''class-add-ivars!'' with: (Lisp call: ''find-class'' with: name) with: v) ifFalse: [
        ^self fail: ''cannot add instance variables: shape fixed by the runtime''].
      ^1].
    (self isWord: ''method'') ifTrue: [
      self skipWord.
      side := self isWord: ''c''.
      self skipLine.
      m := self topMethod.
      target := Lisp call: ''find-class'' with: name.
      side ifTrue: [target := self oopClass: target].
      (Lisp call: ''method-install!'' with: target with: (self oop: m at: 5) with: m) ifFalse: [^self fail: (Lisp at: ''vf-msg'')].
      ^1].
    (self isWord: ''cvar'') ifTrue: [
      self skipWord.
      cv := SysRtBase strdup: self readName.
      self skipLine.
      Lisp call: ''class-add-cvar!'' with: (Lisp call: ''find-class'' with: name) with: cv.
      self doIt = 1 ifFalse: [^0].
      a := Lisp call: ''class-cvar-own'' with: (Lisp call: ''find-class'' with: name) with: cv.
      Lisp call: ''oop-at-put!'' with: a with: 1 with: (Lisp at: ''st-result'').
      ^1].
    ^self fail: ''kernel object: unknown class entry''
  ]
  "définition d''un composite : Composite class>>defineFromSource: (83-composite.st), qui rend nil ou
   le message d''erreur"
  SysRtKernel class >> composite [
    | s r |
    self skipWord.
    Lisp call: ''gc-ensure!'' with: 4096 + (self wordLength quo: 2).
    s := self readHexObject: (Lisp at: ''cls-string'').
    self skipLine.
    r := Lisp call: ''st-send1'' with: (self oop: (Lisp call: ''global-find'' with: ''Composite'') at: 1)
      with: (Lisp call: ''st-symbol'' with: ''defineFromSource:'') with: s.
    (Lisp call: ''bytes-obj?'' with: r) ifTrue: [^self fail: (Lisp call: ''oop-cstr'' with: r)].
    ^1
  ]
  "--- méthodes : place réservée d''un coup pour la méthode et ses blocs (aucune collecte pendant
   leur construction : les objets restent dans des locales)"
  SysRtKernel class >> topMethod [
    <returns: ''Oop''>
    Lisp call: ''gc-ensure!'' with: self methodBound.
    ^self method
  ]
  "majorant des octets alloués par la méthode qui commence en Pos (texte jusqu''à son end, sources)"
  SysRtKernel class >> methodBound [
    | p depth bytes |
    p := Pos.
    depth := 0.
    bytes := 4096.
    [| q |
      q := p.
      [(Memory u8At: q) ~= 10 and: [(Memory u8At: q) ~= 0]] whileTrue: [q := q + 1].
      bytes := bytes + (16 * (q - p + 1)).
      ((Memory u8At: p) = 99 and: [(Memory u8At: p + 1) = 109]) ifTrue: [depth := depth + 1].
      ((Memory u8At: p) = 101 and: [(Memory u8At: p + 1) = 110 and: [(Memory u8At: p + 2) = 100]]) ifTrue: [depth := depth - 1].
      ((Memory u8At: p) = 115 and: [(Memory u8At: p + 4) = 97]) ifTrue: [bytes := bytes + (2 * (q - p))].
      p := q + 1.
      depth > 0 and: [(Memory u8At: q) ~= 0]] whileTrue.
    ^bytes
  ]
  "une méthode (et ses blocs) : chaque objet construit est gardé dans les racines du runtime (relu
   après chaque littéral : un grand entier peut collecter), la méthode faite à la fin"
  SysRtKernel class >> method [
    <returns: ''Oop''>
    | nargs ntemps stack prim nl meta ri m i k v roots |
    ri := Memory at: (Lisp at: ''st-roots'') + 8.
    self skipWord.
    nargs := self readInt.
    ntemps := self readInt.
    stack := self readInt.
    prim := self readInt.
    "sélecteur, ou . pour un bloc (- est un sélecteur)"
    (self isWord: ''.'')
      ifTrue: [self skipWord. Lisp call: ''root-add!'' with: (Lisp at: ''st-nil'')]
      ifFalse: [Lisp call: ''root-add!'' with: (Lisp call: ''st-symbol'' with: self readName)].
    Lisp call: ''root-add!'' with: (Lisp call: ''find-class'' with: self readName).
    meta := self readInt.
    nl := self readInt.
    self skipLine.
    Lisp call: ''root-add!'' with: self source.
    self skipWord.
    k := self countWords.
    Lisp call: ''root-add!'' with: (Lisp call: ''array-new'' with: k).
    i := 0.
    [i < k] whileTrue: [Lisp call: ''oop-at-put!'' with: (Lisp call: ''root-get'' with: ri + 3) with: i with: (self readInt << 1) + 1. i := i + 1].
    self skipLine.
    self skipWord.
    k := self countWords.
    Lisp call: ''root-add!'' with: (Lisp call: ''array-new'' with: k).
    i := 0.
    [i < k] whileTrue: [
      (self isWord: ''-'')
        ifTrue: [self skipWord. Lisp call: ''oop-at-put!'' with: (Lisp call: ''root-get'' with: ri + 4) with: i with: (Lisp at: ''st-nil'')]
        ifFalse: [
          v := Lisp call: ''st-string'' with: self readName.
          Lisp call: ''oop-at-put!'' with: (Lisp call: ''root-get'' with: ri + 4) with: i with: v].
      i := i + 1].
    self skipLine.
    self skipWord.
    Lisp call: ''root-add!'' with: (self readHexObject: (Lisp at: ''cls-bytearray'')).
    self skipLine.
    Lisp call: ''root-add!'' with: (Lisp call: ''array-new'' with: nl).
    i := 0.
    [i < nl] whileTrue: [
      v := self literal.
      Lisp call: ''oop-at-put!'' with: (Lisp call: ''root-get'' with: ri + 6) with: i with: v.
      i := i + 1].
    self skipLine.
    m := Lisp call: ''oop-alloc'' with: (Lisp at: ''cls-method'') with: 0 with: self methodSize.
    roots := Lisp at: ''st-roots''.
    Lisp call: ''oop-at-put!'' with: m with: 0 with: (nargs << 1) + 1.
    Lisp call: ''oop-at-put!'' with: m with: 1 with: (ntemps << 1) + 1.
    Lisp call: ''oop-at-put!'' with: m with: 2 with: (stack << 1) + 1.
    Lisp call: ''oop-at-put!'' with: m with: 3 with: (Lisp call: ''root-get'' with: ri + 6).
    Lisp call: ''oop-at-put!'' with: m with: 4 with: (Lisp call: ''root-get'' with: ri + 5).
    Lisp call: ''oop-at-put!'' with: m with: 5 with: (Lisp call: ''root-get'' with: ri).
    Lisp call: ''oop-at-put!'' with: m with: 6 with: (meta = 1
      ifTrue: [self oopClass: (Lisp call: ''root-get'' with: ri + 1)]
      ifFalse: [Lisp call: ''root-get'' with: ri + 1]).
    Lisp call: ''oop-at-put!'' with: m with: 7 with: (prim << 1) + 1.
    Lisp call: ''oop-at-put!'' with: m with: 8 with: (Lisp call: ''root-get'' with: ri + 2).
    Lisp call: ''oop-at-put!'' with: m with: 9 with: (Lisp call: ''root-get'' with: ri + 3).
    Lisp call: ''oop-at-put!'' with: m with: 10 with: (Lisp call: ''root-get'' with: ri + 4).
    Memory at: roots + 8 put: ri.
    ^m
  ]
  SysRtKernel class >> methodSize [ <constant> ^12 ]
  "src - | src at DÉBUT FIN (source du fichier, ramené à la marge) | src x HEX"
  SysRtKernel class >> source [
    <returns: ''Oop''>
    | s from to |
    self skipWord.
    "fichier changé : pas de source (il est recompilé ensuite)"
    ((self isWord: ''-'') or: [Src = 0 and: [self isWord: ''at'']]) ifTrue: [self skipLine. ^Lisp at: ''st-nil''].
    (self isWord: ''x'') ifTrue: [self skipWord. s := self readHexObject: (Lisp at: ''cls-string''). self skipLine. ^s].
    self skipWord.
    from := self readInt.
    to := self readInt.
    self skipLine.
    s := Lisp call: ''oop-alloc'' with: (Lisp at: ''cls-string'') with: 1 with: (self sliceFrom: from to: to into: 0).
    "aucun point sûr dans sliceFrom:to:into: : l''adresse des octets reste juste"
    self sliceFrom: from to: to into: (s + 24 as: ''Word'').
    ^s
  ]
  "Src[from, to) ; les lignes suivantes perdent jusqu''à col blancs de tête (col : blancs de tête de
   la ligne de from), comme StParser>>sliceFrom:to: ; écrit en out (si out n''est pas 0), rend la taille"
  SysRtKernel class >> sliceFrom: from to: to into: out [
    | k col i n c |
    k := from.
    [k > 0 and: [(Memory u8At: Src + k - 1) ~= 10]] whileTrue: [k := k - 1].
    col := 0.
    [k + col < from and: [(Memory u8At: Src + k + col) = 32 or: [(Memory u8At: Src + k + col) = 9]]] whileTrue: [col := col + 1].
    i := from.
    n := 0.
    [i < to] whileTrue: [
      c := Memory u8At: Src + i.
      out = 0 ifFalse: [Memory u8At: out + n put: c].
      n := n + 1.
      i := i + 1.
      (c = 10 and: [col > 0]) ifTrue: [| j |
        j := 0.
        [j < col and: [i < to and: [(Memory u8At: Src + i) = 32 or: [(Memory u8At: Src + i) = 9]]]] whileTrue: [i := i + 1. j := j + 1]]].
    ^n
  ]
  SysRtKernel class >> literal [
    <returns: ''Oop''>
    | r |
    (self isWord: ''int'') ifTrue: [| k | self skipWord. k := self readInt. self skipLine. ^(k << 1) + 1 as: ''Oop''].
    (self isWord: ''sym'') ifTrue: [self skipWord. r := Lisp call: ''st-symbol'' with: self readName. self skipLine. ^r].
    (self isWord: ''global'') ifTrue: [self skipWord. r := Lisp call: ''global-ref'' with: self readName. self skipLine. ^r].
    (self isWord: ''str'') ifTrue: [self skipWord. r := self readHexObject: (Lisp at: ''cls-string''). self skipLine. ^r].
    (self isWord: ''block'') ifTrue: [self skipLine. ^self method].
    (self isWord: ''char'') ifTrue: [self skipWord. r := Lisp call: ''st-char'' with: self readInt. self skipLine. ^r].
    (self isWord: ''array'') ifTrue: [| n i ri v |
      self skipWord.
      n := self readInt.
      self skipLine.
      ri := Memory at: (Lisp at: ''st-roots'') + 8.
      Lisp call: ''root-add!'' with: (Lisp call: ''array-new'' with: n).
      i := 0.
      [i < n] whileTrue: [
        v := self literal.
        Lisp call: ''oop-at-put!'' with: (Lisp call: ''root-get'' with: ri) with: i with: v.
        i := i + 1].
      r := Lisp call: ''root-get'' with: ri.
      Memory at: (Lisp at: ''st-roots'') + 8 put: ri.
      ^r].
    (self isWord: ''cvar'') ifTrue: [| c |
      self skipWord.
      c := Lisp call: ''find-class'' with: self readName.
      r := Lisp call: ''class-add-cvar!'' with: c with: self readName.
      self skipLine.
      ^r].
    (self isWord: ''nil'') ifTrue: [self skipLine. ^Lisp at: ''st-nil''].
    (self isWord: ''true'') ifTrue: [self skipLine. ^Lisp at: ''st-true''].
    (self isWord: ''false'') ifTrue: [self skipLine. ^Lisp at: ''st-false''].
    (self isWord: ''symx'') ifTrue: [self skipWord. r := Lisp call: ''st-symbol'' with: self readHexName. self skipLine. ^r].
    (self isWord: ''bytes'') ifTrue: [self skipWord. r := self readHexObject: (Lisp at: ''cls-bytearray''). self skipLine. ^r].
    (self isWord: ''float'') ifTrue: [self skipWord. r := Lisp call: ''st-float'' with: self readHex. self skipLine. ^r].
    (self isWord: ''large'') ifTrue: [| s |
      self skipWord.
      s := Lisp call: ''st-string'' with: self readName.
      r := Lisp call: ''lg-read'' with: s with: 16.
      self skipLine.
      ^r].
    self fail: ''kernel object: unknown literal''.
    self skipLine.
    ^Lisp at: ''st-nil''
  ]
  "--- lecture du texte"
  "le mot en Pos est la chaîne C w (suivi d''un blanc, d''une fin de ligne ou de la fin)"
  SysRtKernel class >> isWord: w [
    | k |
    k := 0.
    [(Memory u8At: w + k) ~= 0] whileTrue: [
      (Memory u8At: Pos + k) = (Memory u8At: w + k) ifFalse: [^false].
      k := k + 1].
    ^(Memory u8At: Pos + k) <= 32
  ]
  SysRtKernel class >> skipWord [
    [(Memory u8At: Pos) > 32] whileTrue: [Pos := Pos + 1].
    (Memory u8At: Pos) = 32 ifTrue: [Pos := Pos + 1]
  ]
  SysRtKernel class >> skipLine [
    [(Memory u8At: Pos) ~= 10 and: [(Memory u8At: Pos) ~= 0]] whileTrue: [Pos := Pos + 1].
    (Memory u8At: Pos) = 10 ifTrue: [Pos := Pos + 1]
  ]
  SysRtKernel class >> wordLength [
    | k |
    k := 0.
    [(Memory u8At: Pos + k) > 32] whileTrue: [k := k + 1].
    ^k
  ]
  "mots qui restent sur la ligne"
  SysRtKernel class >> countWords [
    | p n |
    p := Pos.
    n := 0.
    [(Memory u8At: p) = 32] whileTrue: [p := p + 1].
    [(Memory u8At: p) > 32] whileTrue: [
      n := n + 1.
      [(Memory u8At: p) > 32] whileTrue: [p := p + 1].
      [(Memory u8At: p) = 32] whileTrue: [p := p + 1]].
    ^n
  ]
  SysRtKernel class >> readInt [
    | n neg |
    n := 0.
    neg := (Memory u8At: Pos) = 45.
    neg ifTrue: [Pos := Pos + 1].
    [(Memory u8At: Pos) >= 48 and: [(Memory u8At: Pos) <= 57]] whileTrue: [
      n := n * 10 + ((Memory u8At: Pos) - 48).
      Pos := Pos + 1].
    (Memory u8At: Pos) = 32 ifTrue: [Pos := Pos + 1].
    ^neg ifTrue: [n negated] ifFalse: [n]
  ]
  "un nombre en hexadécimal, sur 64 bits"
  SysRtKernel class >> readHex [
    | n |
    n := 0.
    [(Memory u8At: Pos) > 32] whileTrue: [n := (n << 4) bitOr: (self hexDigit: (Memory u8At: Pos)). Pos := Pos + 1].
    (Memory u8At: Pos) = 32 ifTrue: [Pos := Pos + 1].
    ^n
  ]
  SysRtKernel class >> hexDigit: c [ ^c <= 57 ifTrue: [c - 48] ifFalse: [(c bitOr: 32) - 87] ]
  "le mot en Pos copié dans Buf (chaîne C)"
  SysRtKernel class >> readName [
    | k |
    k := 0.
    [(Memory u8At: Pos) > 32] whileTrue: [Memory u8At: Buf + k put: (Memory u8At: Pos). k := k + 1. Pos := Pos + 1].
    Memory u8At: Buf + k put: 0.
    (Memory u8At: Pos) = 32 ifTrue: [Pos := Pos + 1].
    ^Buf
  ]
  "le mot en Pos, des octets en hexadécimal, décodé dans Buf (chaîne C)"
  SysRtKernel class >> readHexName [
    | k |
    k := 0.
    [(Memory u8At: Pos) > 32] whileTrue: [
      Memory u8At: Buf + k put: ((self hexDigit: (Memory u8At: Pos)) << 4) + (self hexDigit: (Memory u8At: Pos + 1)).
      k := k + 1.
      Pos := Pos + 2].
    Memory u8At: Buf + k put: 0.
    (Memory u8At: Pos) = 32 ifTrue: [Pos := Pos + 1].
    ^Buf
  ]
  "le mot en Pos, des octets en hexadécimal, en objet d''octets de la classe cls"
  SysRtKernel class >> readHexObject: cls [
    <args: #(''Oop'') returns: ''Oop''>
    | n o k |
    n := self wordLength quo: 2.
    o := Lisp call: ''oop-alloc'' with: cls with: 1 with: n.
    k := 0.
    [k < n] whileTrue: [
      Memory u8At: o + 24 + k put: ((self hexDigit: (Memory u8At: Pos)) << 4) + (self hexDigit: (Memory u8At: Pos + 1)).
      k := k + 1.
      Pos := Pos + 2].
    (Memory u8At: Pos) = 32 ifTrue: [Pos := Pos + 1].
    ^o
  ]
  SysRtKernel class >> oop: o at: i [ <args: #(''Oop'' ''Word'') returns: ''Oop''> ^(Memory at: o + 24 + (8 * i)) as: ''Oop'' ]
  SysRtKernel class >> catNote: name cat: cat unit: unit [
    <lisp: ''cat-note!''>
    (cat or: [unit]) ifTrue: [(Lisp at: ''cat-loaded'') = 0 ifTrue: [Lisp at: ''cat-loaded'' put: (SysRtBase vecNew)]. SysRtBase vecPush: (Lisp at: ''cat-loaded'') x: name. SysRtBase vecPush: (Lisp at: ''cat-loaded'') x: (cat ifTrue: [SysRtBase strdup: cat] ifFalse: [0]). ^SysRtBase vecPush: (Lisp at: ''cat-loaded'') x: unit].
    ^0
  ]
  SysRtKernel class >> loadError: line msg: msg [
    <lisp: ''load-error!''>
    (Lisp at: ''load-capture'') ifTrue: [SysRtBase sbPuts: (Lisp at: ''load-capture'') s: ''error line ''. SysRtBase sbInt: (Lisp at: ''load-capture'') n: line. SysRtBase sbPuts: (Lisp at: ''load-capture'') s: '': ''. SysRtBase sbPuts: (Lisp at: ''load-capture'') s: msg. SysRtBase sbPutc: (Lisp at: ''load-capture'') c: 10] ifFalse: [self loadErrorOut: line msg: msg].
    Lisp at: ''load-ok'' put: 0
  ]
  SysRtKernel class >> loadErrorOut: line msg: msg [
    <lisp: ''load-error-out!''>
    Lisp call: ''repl-color!'' with: ''31''.
    Lisp call: ''st-puts'' with: ''error line ''.
    Lisp call: ''put-int'' with: line.
    Lisp call: ''st-puts'' with: '': ''.
    Lisp call: ''st-puts'' with: msg.
    Lisp call: ''st-putc'' with: 10.
    Lisp call: ''repl-color!'' with: ''0''.
    Lisp at: ''load-ok'' put: 0
  ]
  SysRtKernel class >> oopClass: o [
    <inline>
    <arg: #o type: ''Oop''>
    <returns: ''Oop''>
    ^(o bitAnd: 3) = 0 ifTrue: [(Memory at: o) as: ''Oop''] ifFalse: [(o bitAnd: 1) = 1 ifTrue: [Lisp at: ''cls-smallint''] ifFalse: [Lisp at: ''cls-smallfloat'']]
  ]
]' ]
  "10-object.lisp : modèle objet (allocation, classes, globales, symboles, recherche des méthodes, création des classes de l'amorçage) ; étape 8 (#308)"
  SysRuntime class >> objectSource [ ^'SysModule subclass: SysRtObject [
  SysRtObject class >> isFloatImmOk: w [
    <lisp: ''float-imm-ok?''>
    | e |
    e := (w >>> 52) bitAnd: 2047.
    ^(w << 1) = 0 or: [e > 896 and: [e < 1152]]
  ]
  SysRtObject class >> floatImm: w [
    <lisp: ''float-imm''>
    | rot |
    rot := (w << 1) bitOr: (w >>> 63).
    (w << 1) = 0 ifTrue: [^(rot << 3) bitOr: 2].
    ^(((((rot >>> 53) - 896) << 53) bitOr: (rot bitAnd: self floatLowMask)) << 3) bitOr: 2
  ]
  SysRtObject class >> floatCanon: w [
    <lisp: ''float-canon''>
    (Float equal: w to: w) ifTrue: [^w].
    ^9221120237041090560
  ]
  SysRtObject class >> floatObj: w0 [
    <lisp: ''float-obj''>
    <returns: ''Oop''>
    | w b |
    w := self floatCanon: w0.
    (self isFloatImmOk: w) ifTrue: [^(self floatImm: w) as: ''Oop''].
    b := self newSized: (Lisp at: ''cls-boxedfloat'') n: 1.
    Memory at: b + 24 put: w.
    Lisp call: ''freeze!'' with: b.
    ^b
  ]
  SysRtObject class >> floatImmBits: v [
    <lisp: ''float-imm-bits''>
    | r rot |
    r := v >>> 3.
    r <= 1 ifTrue: [^r << 63].
    rot := (((r >>> 53) + 896) << 53) bitOr: (r bitAnd: self floatLowMask).
    ^(rot >>> 1) bitOr: (rot << 63)
  ]
  SysRtObject class >> setOopClass: o c: c [
    <lisp: ''set-oop-class!''>
    "la barrière elle-même : le mot de classe écrit, puis wb:v:"
    <barrier>
    <arg: #o type: ''Oop''>
    <arg: #c type: ''Oop''>
    Memory at: o put: c.
    ^self wb: o v: c
  ]
  SysRtObject class >> oopOid: o [
    <lisp: ''oop-oid''>
    <arg: #o type: ''Oop''>
    ^Memory at: o + 8
  ]
  SysRtObject class >> wb: o v: v [
    <lisp: ''wb!''>
    <arg: #v type: ''Oop''>
    <arg: #o type: ''Oop''>
    v >= (Lisp at: ''nur-lo'') ifTrue: [v < (Lisp at: ''nur-hi'') ifTrue: [o < (Lisp at: ''sth-end'') ifTrue: [o >= (Lisp at: ''sth-base'') ifTrue: [Lisp call: ''rs-add!'' with: o]]]].
    (Lisp at: ''by-n'') ifTrue: [(Lisp call: ''by?'' with: v) ifTrue: [o < (Lisp at: ''sth-end'') ifTrue: [o >= (Lisp at: ''sth-base'') ifTrue: [Lisp call: ''rs-add!'' with: o]]]].
    o < (Lisp at: ''perm-hi'') ifTrue: [Lisp call: ''perm-note!'' with: o with: v].
    (Lisp at: ''gc-marking'') ifTrue: [^Lisp call: ''gc-shade!'' with: v].
    ^0
  ]
  SysRtObject class >> wbAt: o p: p v: v [
    <lisp: ''wb-at!''>
    <arg: #v type: ''Oop''>
    <arg: #p type: ''Oop''>
    <arg: #o type: ''Oop''>
    v >= (Lisp at: ''nur-lo'') ifTrue: [v < (Lisp at: ''nur-hi'') ifTrue: [o < (Lisp at: ''sth-end'') ifTrue: [o >= (Lisp at: ''sth-base'') ifTrue: [Lisp call: ''remember-at!'' with: o with: p]]]].
    (Lisp at: ''by-n'') ifTrue: [(Lisp call: ''by?'' with: v) ifTrue: [o < (Lisp at: ''sth-end'') ifTrue: [o >= (Lisp at: ''sth-base'') ifTrue: [Lisp call: ''remember-at!'' with: o with: p]]]].
    o < (Lisp at: ''perm-hi'') ifTrue: [Lisp call: ''perm-note!'' with: o with: v].
    (Lisp at: ''gc-marking'') ifTrue: [^Lisp call: ''gc-shade-at!'' with: o with: p with: v].
    ^0
  ]
  SysRtObject class >> oopAtPut: o i: i v: v [
    <lisp: ''oop-at-put!''>
    "la barrière elle-même : la case écrite, puis wbAt:p:v:"
    <barrier>
    <arg: #v type: ''Oop''>
    <arg: #o type: ''Oop''>
    | p |
    p := (o + 24) + (8 * i).
    Memory at: p put: v.
    ^self wbAt: o p: p v: v
  ]
  SysRtObject class >> barrier: o [
    <lisp: ''barrier!''>
    <arg: #o type: ''Oop''>
    ((Memory at: o + 16) bitAnd: 72) ifTrue: [^self barrierHit: o].
    ^0
  ]
  SysRtObject class >> barrierHit: o [
    <lisp: ''barrier-hit!''>
    <arg: #o type: ''Oop''>
    ((Memory at: o + 16) bitAnd: 8) ifTrue: [Lisp call: ''st-fail!'' with: ''write into a read-only object''].
    ((Memory at: o + 16) bitAnd: self metaWatched) ifTrue: [^self barrierWatched: o].
    ^0
  ]
  SysRtObject class >> barrierWatched: o [
    <lisp: ''barrier-watched!''>
    <arg: #o type: ''Oop''>
    Memory at: o + 16 put: ((Memory at: o + 16) bitXor: self metaWatched).
    ((Lisp at: ''st-dirty'') and: [((Lisp at: ''st-dirty-count'') + 1) < (self oopSize: (Lisp at: ''st-dirty''))]) ifTrue: [self oopAtPut: (Lisp at: ''st-dirty'') i: (Lisp at: ''st-dirty-count'') v: o. self oopAtPut: (Lisp at: ''st-dirty'') i: (Lisp at: ''st-dirty-count'') + 1 v: ((Lisp at: ''ip-proc'') ifTrue: [(Lisp at: ''ip-proc'')] ifFalse: [(Lisp at: ''st-nil'')]). Lisp at: ''st-dirty-count'' put: (Lisp at: ''st-dirty-count'') + 2] ifFalse: [Lisp at: ''st-dirty-overflow'' put: 1].
    (Lisp at: ''st-dirty-raise'') ifTrue: [^Sys raise: self dbVector].
    ^0
  ]
  SysRtObject class >> dataWords: fmt n: n [
    <lisp: ''data-words''>
    fmt = self fmtBytes ifTrue: [^(n + 7) >> 3].
    ^n
  ]
  SysRtObject class >> oopAlloc: class fmt: fmt n: n [
    <lisp: ''oop-alloc''>
    "en-tête d''un objet qu''on vient d''allouer : mémorisé plus bas s''il est ancien"
    <barrier>
    <returns: ''Oop''>
    <arg: #class type: ''Oop''>
    | words total o |
    words := self dataWords: fmt n: n.
    total := 24 + (8 * words).
    o := (Lisp at: ''om-free'').
    ((o + total) > (Lisp at: ''om-limit'') or: [total > (Lisp at: ''young-max'')]) ifTrue: [o := Lisp call: ''old-alloc'' with: total. o = 0 ifTrue: [Sys trap: 2]. Lisp at: ''gc-alloc-acc'' put: (Lisp at: ''gc-alloc-acc'') + total] ifFalse: [Lisp at: ''om-free'' put: o + total].
    Memory at: o put: class.
    Memory at: o + 8 put: (Lisp at: ''next-oid'').
    Lisp at: ''next-oid'' put: (Lisp at: ''next-oid'') + 1.
    Memory at: o + 16 put: ((n << 8) bitOr: fmt).
    self fillWords: o + 24 end: o + total v: (fmt = self fmtPtr ifTrue: [(Lisp at: ''st-nil'') as: ''Word''] ifFalse: [0]).
    o < (Lisp at: ''nur-lo'') ifTrue: [((Lisp call: ''ct-big?'' with: o) not or: [(self isYoung: class) or: [self isYoung: (Lisp at: ''st-nil'')]]) ifTrue: [Lisp call: ''remember!'' with: o]. Lisp call: ''gc-color-new!'' with: o. total > (Lisp at: ''young-max'') ifTrue: [Lisp call: ''by-new!'' with: o with: total]].
    ^o as: ''Oop''
  ]
  SysRtObject class >> fillWords: p end: end v: v [
    <lisp: ''fill-words!''>
    p < end ifTrue: [^Memory fill: p words: (end - p) >> 3 with: v].
    ^0
  ]
  SysRtObject class >> classSuper: c [
    <lisp: ''class-super''>
    <returns: ''Oop''>
    <arg: #c type: ''Oop''>
    ^self oopAt: c i: self clsSuper
  ]
  SysRtObject class >> classFmt: c [
    <lisp: ''class-fmt''>
    <arg: #c type: ''Oop''>
    ^self intVal: (self oopAt: c i: self clsFormat)
  ]
  SysRtObject class >> classFixed: c [
    <lisp: ''class-fixed''>
    <arg: #c type: ''Oop''>
    ^self intVal: (self oopAt: c i: self clsFixed)
  ]
  SysRtObject class >> className: c [
    <lisp: ''class-name''>
    <returns: ''Oop''>
    <arg: #c type: ''Oop''>
    ^self oopAt: c i: self clsName
  ]
  SysRtObject class >> makeClass: name super: super2 fmt: fmt fixed: fixed [
    <lisp: ''make-class''>
    <arg: #super2 type: ''Oop''>
    <var: #meta type: ''Oop''>
    <var: #c type: ''Oop''>
    <returns: ''Oop''>
    | meta c |
    meta := (self oopAlloc: (Lisp at: ''cls-metaclass'') fmt: self fmtPtr n: self clsSlots) as: ''Oop''.
    c := (self oopAlloc: (0 as: ''Oop'') fmt: self fmtPtr n: self clsSlots) as: ''Oop''.
    self oopAtPut: meta i: self clsSuper v: (super2 = (Lisp at: ''st-nil'') ifTrue: [(Lisp at: ''cls-class'')] ifFalse: [self oopClass: super2]).
    self oopAtPut: meta i: self clsFormat v: (self stInt: self fmtPtr).
    self oopAtPut: meta i: self clsFixed v: (self stInt: self clsSlots).
    self oopAtPut: meta i: self clsThis v: c.
    self setOopClass: c c: meta.
    (self isPtr: super2) ifTrue: [super2 ~= (Lisp at: ''st-nil'') ifTrue: [Memory at: super2 + 16 put: ((Memory at: super2 + 16) bitOr: 4)]].
    self oopAtPut: c i: self clsSuper v: super2.
    self oopAtPut: c i: self clsFormat v: (self stInt: fmt).
    self oopAtPut: c i: self clsFixed v: (self stInt: fixed).
    self oopAtPut: c i: self clsName v: (self stSymbol: name).
    self classGenBump.
    ((Lisp at: ''st-globals'') ~= 0 and: [(Lisp at: ''class-private'') not]) ifTrue: [self globalDefine: name value: c].
    ^c
  ]
  SysRtObject class >> stString: s [
    <lisp: ''st-string''>
    <returns: ''Oop''>
    | n o |
    n := Memory stringLength: s.
    o := self oopAlloc: (Lisp at: ''cls-string'') fmt: self fmtBytes n: n.
    SysRtBase memcpy: o + 24 src: s n: n.
    ^o
  ]
  SysRtObject class >> stSymbol: s [
    <lisp: ''st-symbol''>
    <returns: ''Oop''>
    | n o |
    (Lisp at: ''sym-table'') = 0 ifTrue: [Lisp at: ''sym-table'' put: (SysRtBase hashNew: 1)].
    (SysRtBase hashHas: (Lisp at: ''sym-table'') k: s) ifTrue: [^(SysRtBase hashGet: (Lisp at: ''sym-table'') k: s) as: ''Oop''].
    n := SysRtBase strlen: s.
    o := self oopAlloc: (Lisp at: ''cls-symbol'') fmt: self fmtBytes n: n.
    SysRtBase memcpy: o + 24 src: s n: n.
    Lisp call: ''freeze!'' with: o.
    SysRtBase hashPut: (Lisp at: ''sym-table'') k: (SysRtBase strdup: s) v: o.
    ^o
  ]
  SysRtObject class >> stPutStr: o [
    <lisp: ''st-put-str''>
    <arg: #o type: ''Oop''>
    | i |
    i := 0.
    [i < (self oopSize: o)] whileTrue: [Lisp call: ''st-putc'' with: (self oopByteAt: o i: i). i := i + 1]
  ]
  SysRtObject class >> stStr: o s: s [
    <lisp: ''st-str=''>
    <arg: #o type: ''Oop''>
    | n |
    n := self oopSize: o.
    ^n = (Memory stringLength: s) and: [(Memory compare: o + 24 with: s count: n) = 0]
  ]
  SysRtObject class >> globalsInit [
    <lisp: ''globals-init!''>
    Lisp at: ''st-globals'' put: (self arrayNew: 64).
    Lisp at: ''glob-index'' put: (SysRtBase hashNew: 1).
    Lisp at: ''glob-names'' put: (SysRtBase vecNew).
    Lisp at: ''glob-count'' put: 0
  ]
  SysRtObject class >> globalFind: name [
    <lisp: ''global-find''>
    <returns: ''Oop''>
    (SysRtBase hashHas: (Lisp at: ''glob-index'') k: name) ifTrue: [^self oopAt: (Lisp at: ''st-globals'') i: (SysRtBase hashGet: (Lisp at: ''glob-index'') k: name) - 1].
    ^(0) as: ''Oop''
  ]
  SysRtObject class >> globalDefine: name value: value [
    <lisp: ''global-define!''>
    <var: #a type: ''Oop''>
    <arg: #value type: ''Oop''>
    <var: #na type: ''Oop''>
    <var: #bigger type: ''Oop''>
    <returns: ''Oop''>
    | a bigger j na |
    a := self globalFind: name.
    ((self isClassLike: value) or: [a and: [self isClassLike: (self oopAt: a i: 1)]]) ifTrue: [self classGenBump].
    a ifTrue: [self oopAtPut: a i: 1 v: value. ^a].
    (Lisp at: ''glob-count'') >= (self oopSize: (Lisp at: ''st-globals'')) ifTrue: [bigger := (self arrayNew: 2 * (self oopSize: (Lisp at: ''st-globals''))) as: ''Oop''. j := 0. [j < (Lisp at: ''glob-count'')] whileTrue: [self oopAtPut: bigger i: j v: (self oopAt: (Lisp at: ''st-globals'') i: j). j := j + 1]. Lisp at: ''st-globals'' put: bigger].
    na := (self stAssoc: (self stSymbol: name) value: value) as: ''Oop''.
    self oopAtPut: (Lisp at: ''st-globals'') i: (Lisp at: ''glob-count'') v: na.
    Lisp at: ''glob-count'' put: (Lisp at: ''glob-count'') + 1.
    SysRtBase hashPut: (Lisp at: ''glob-index'') k: (SysRtBase strdup: name) v: (Lisp at: ''glob-count'').
    SysRtBase vecPush: (Lisp at: ''glob-names'') x: (SysRtBase strdup: name).
    ^na
  ]
  SysRtObject class >> globalRemove: name [
    <lisp: ''global-remove!''>
    | i last a lname |
    (SysRtBase hashHas: (Lisp at: ''glob-index'') k: name) ifTrue: [i := (SysRtBase hashGet: (Lisp at: ''glob-index'') k: name) - 1. last := (Lisp at: ''glob-count'') - 1. (self isClassLike: (self oopAt: (self oopAt: (Lisp at: ''st-globals'') i: i) i: 1)) ifTrue: [self classGenBump]. SysRtBase hashRemove: (Lisp at: ''glob-index'') k: name. i ~= last ifTrue: [a := self oopAt: (Lisp at: ''st-globals'') i: last. lname := SysRtBase vecGet: (Lisp at: ''glob-names'') i: last. self oopAtPut: (Lisp at: ''st-globals'') i: i v: a. SysRtBase vecSet: (Lisp at: ''glob-names'') i: i x: lname. SysRtBase hashPut: (Lisp at: ''glob-index'') k: lname v: i + 1]. Memory at: (Lisp at: ''glob-names'') + 8 put: last. self oopAtPut: (Lisp at: ''st-globals'') i: last v: (Lisp at: ''st-nil''). Lisp at: ''glob-count'' put: last. ^1].
    ^0
  ]
  SysRtObject class >> globalRef: name [
    <lisp: ''global-ref''>
    <returns: ''Oop''>
    | a |
    a := self globalFind: name.
    a ifTrue: [^a].
    ^self globalDefine: name value: (Lisp at: ''st-nil'')
  ]
  SysRtObject class >> stChar: code [
    <lisp: ''st-char''>
    <returns: ''Oop''>
    <var: #c type: ''Oop''>
    | c |
    (code >= 0 and: [code < 256]) ifTrue: [^self oopAt: (Lisp at: ''st-chartab'') i: code].
    c := (self newInstance: (Lisp at: ''cls-character'')) as: ''Oop''.
    self oopAtPut: c i: 0 v: (self stInt: code).
    ^(c) as: ''Oop''
  ]
  SysRtObject class >> stAssoc: key value: value [
    <lisp: ''st-assoc''>
    <var: #a type: ''Oop''>
    <arg: #value type: ''Oop''>
    <arg: #key type: ''Oop''>
    <returns: ''Oop''>
    | a |
    a := (self oopAlloc: (Lisp at: ''cls-assoc'') fmt: self fmtPtr n: 2) as: ''Oop''.
    self oopAtPut: a i: 0 v: key.
    self oopAtPut: a i: 1 v: value.
    ^a
  ]
  SysRtObject class >> arrayNew: n [
    <lisp: ''array-new''>
    <returns: ''Oop''>
    ^self oopAlloc: (Lisp at: ''cls-array'') fmt: self fmtPtr n: n
  ]
  SysRtObject class >> newInstance: c [
    <lisp: ''new-instance''>
    <returns: ''Oop''>
    <arg: #c type: ''Oop''>
    Memory at: c + 16 put: ((Memory at: c + 16) bitOr: 4).
    ^self oopAlloc: c fmt: (self classFmt: c) n: (self classFixed: c)
  ]
  SysRtObject class >> newSized: c n: n [
    <lisp: ''new-sized''>
    <returns: ''Oop''>
    <arg: #c type: ''Oop''>
    Memory at: c + 16 put: ((Memory at: c + 16) bitOr: 4).
    (self classFmt: c) = self fmtBytes ifTrue: [^self oopAlloc: c fmt: self fmtBytes n: (self classFixed: c) + n].
    ^self oopAlloc: c fmt: (self classFmt: c) n: (self classFixed: c) + n
  ]
  SysRtObject class >> isKindOf: o c: c [
    <lisp: ''kind-of?''>
    <var: #k type: ''Oop''>
    <arg: #o type: ''Oop''>
    | k found |
    k := self oopClass: o.
    found := 0.
    [found not and: [k ~= (Lisp at: ''st-nil'')]] whileTrue: [k = c ifTrue: [found := 1] ifFalse: [k := self classSuper: k]].
    ^found
  ]
  SysRtObject class >> selHash: sel cap: cap [
    <lisp: ''sel-hash''>
    <arg: #sel type: ''Oop''>
    ^(((self oopOid: sel) * 2654435769) >> 3) bitAnd: (cap - 1)
  ]
  SysRtObject class >> mdictGrow: c [
    <lisp: ''mdict-grow!''>
    <var: #d type: ''Oop''>
    <arg: #c type: ''Oop''>
    | old newSize d cap j s i done |
    old := self oopAt: c i: self clsMethods.
    newSize := 2 * (self oopSize: old).
    d := (self arrayNew: newSize) as: ''Oop''.
    cap := newSize >> 1.
    j := 0.
    [j < (self oopSize: old)] whileTrue: [s := self oopAt: old i: j. s ~= (Lisp at: ''st-nil'') ifTrue: [i := self selHash: s cap: cap. done := 0. [done not] whileTrue: [(self oopAt: d i: i * 2) = (Lisp at: ''st-nil'') ifTrue: [self oopAtPut: d i: i * 2 v: s. self oopAtPut: d i: (i * 2) + 1 v: (self oopAt: old i: j + 1). done := 1] ifFalse: [i := (i + 1) bitAnd: (cap - 1)]]]. j := j + 2].
    ^self oopAtPut: c i: self clsMethods v: (Lisp call: ''frozen-table'' with: d)
  ]
  SysRtObject class >> classAddMethod: c sel: sel m: m [
    <lisp: ''class-add-method!''>
    <var: #d type: ''Oop''>
    <arg: #c type: ''Oop''>
    <arg: #sel type: ''Oop''>
    <arg: #m type: ''Oop''>
    <returns: ''Oop''>
    | d cap i done s mc |
    d := self oopAt: c i: self clsMethods.
    d = (Lisp at: ''st-nil'') ifTrue: [d := (self arrayNew: 16) as: ''Oop''. self oopAtPut: c i: self clsMethods v: (Lisp call: ''frozen-table'' with: d). self oopAtPut: c i: self clsMcount v: (self stInt: 0)].
    cap := (self oopSize: d) >> 1.
    i := self selHash: sel cap: cap.
    done := 0.
    [done not] whileTrue: [s := self oopAt: d i: i * 2. s = (Lisp at: ''st-nil'') ifTrue: [self oopAtPut: d i: i * 2 v: sel. self oopAtPut: d i: (i * 2) + 1 v: m. self classGenBump. mc := (self intVal: (self oopAt: c i: self clsMcount)) + 1. self oopAtPut: c i: self clsMcount v: (self stInt: mc). mc > (cap >> 1) ifTrue: [self mdictGrow: c]. done := 1] ifFalse: [s = sel ifTrue: [self oopAtPut: d i: (i * 2) + 1 v: m. done := 1] ifFalse: [i := (i + 1) bitAnd: (cap - 1)]]].
    self mcFlush.
    ^m
  ]
  SysRtObject class >> classOwnMethod: c sel: sel [
    <lisp: ''class-own-method''>
    <var: #found type: ''Oop''>
    <arg: #c type: ''Oop''>
    <returns: ''Oop''>
    <arg: #sel type: ''Oop''>
    | d found cap i done s |
    d := self oopAt: c i: self clsMethods.
    found := (0) as: ''Oop''.
    d ~= (Lisp at: ''st-nil'') ifTrue: [cap := (self oopSize: d) >> 1. i := self selHash: sel cap: cap. done := 0. [done not] whileTrue: [s := self oopAt: d i: i * 2. s = sel ifTrue: [found := self oopAt: d i: (i * 2) + 1. done := 1] ifFalse: [s = (Lisp at: ''st-nil'') ifTrue: [done := 1] ifFalse: [i := (i + 1) bitAnd: (cap - 1)]]]].
    ^found
  ]
  SysRtObject class >> lookup: c sel: sel [
    <lisp: ''lookup''>
    <var: #found type: ''Oop''>
    <var: #c2 type: ''Oop''>
    <returns: ''Oop''>
    <arg: #sel type: ''Oop''>
    | c2 found start |
    c2 := (c) as: ''Oop''.
    found := (self mcProbe: c2 sel: sel) as: ''Oop''.
    found ~= 0 ifTrue: [^found].
    ((Lisp at: ''fwd-live'') and: [(Lisp call: ''class-obj?'' with: c2) not]) ifTrue: [^(-1) as: ''Oop''].
    start := c2.
    [found not and: [c2 ~= (Lisp at: ''st-nil'')]] whileTrue: [found := (self classOwnMethod: c2 sel: sel) as: ''Oop''. c2 := self classSuper: c2].
    found ifTrue: [found := Lisp call: ''opt-redirect'' with: found. self mcStore: start sel: sel method: found].
    Lisp call: ''probe-lookup-miss!'' with: start with: sel with: found.
    ^found
  ]
  SysRtObject class >> mcFlush [
    <lisp: ''mc-flush!''>
    Lisp at: ''mc-epoch'' put: (Lisp at: ''mc-epoch'') + 1
  ]
  SysRtObject class >> classGenBump [
    <lisp: ''class-gen-bump!''>
    Lisp at: ''class-gen'' put: (Lisp at: ''class-gen'') + 1
  ]
  SysRtObject class >> isClassLike: v [
    <lisp: ''class-like?''>
    <arg: #v type: ''Oop''>
    ^(self isPtr: v) and: [(v ~= (Lisp at: ''st-nil'')) and: [(self isPtr: (self oopClass: v)) and: [((self oopClass: v) ~= 0) and: [(self oopClass: (self oopClass: v)) = (Lisp at: ''cls-metaclass'')]]]]
  ]
  SysRtObject class >> mcProbe: class sel: sel [
    <lisp: ''mc-probe''>
    <arg: #class type: ''Oop''>
    <arg: #sel type: ''Oop''>
    "trouvée dans la seconde case : échangée avec la première, que send! regarde seul en ligne (sinon une
     paire repoussée par une autre de même indice paie la sonde à chaque envoi, tant que rien ne la remet)"
    | i base b2 k w m |
    i := ((class bitXor: sel) >> 4) bitAnd: (self mcSize - 1).
    base := (Lisp at: ''mc-data'') + (i << 5).
    ((Memory at: base) = class and: [((Memory at: base + 8) = sel) and: [(Memory at: base + 24) = (Lisp at: ''mc-epoch'')]]) ifTrue: [^Memory at: base + 16].
    b2 := (Lisp at: ''mc-data'') + ((i bitXor: 1) << 5).
    ((Memory at: b2) = class and: [((Memory at: b2 + 8) = sel) and: [(Memory at: b2 + 24) = (Lisp at: ''mc-epoch'')]]) ifTrue: [
      m := Memory at: b2 + 16.
      k := 0.
      [k < 32] whileTrue: [w := Memory at: base + k. Memory at: base + k put: (Memory at: b2 + k). Memory at: b2 + k put: w. k := k + 8].
      ^m].
    ^0
  ]
  SysRtObject class >> mcStore: class sel: sel method: method [
    <lisp: ''mc-store!''>
    "cache des méthodes, hors du tas : vidé par la collecte mineure s''il désigne un objet jeune (mc-young)"
    <barrier>
    <arg: #method type: ''Oop''>
    <arg: #class type: ''Oop''>
    <arg: #sel type: ''Oop''>
    | i base b2 |
    ((self isYoung: class) or: [(self isYoung: sel) or: [self isYoung: method]]) ifTrue: [Lisp at: ''mc-young'' put: 1].
    i := ((class bitXor: sel) >> 4) bitAnd: (self mcSize - 1).
    base := (Lisp at: ''mc-data'') + (i << 5).
    ((Memory at: base + 24) = (Lisp at: ''mc-epoch'') and: [(Memory at: base) ~= class or: [(Memory at: base + 8) ~= sel]]) ifTrue: [b2 := (Lisp at: ''mc-data'') + ((i bitXor: 1) << 5). Memory at: b2 put: (Memory at: base). Memory at: b2 + 8 put: (Memory at: base + 8). Memory at: b2 + 16 put: (Memory at: base + 16). Memory at: b2 + 24 put: (Lisp at: ''mc-epoch'')].
    Memory at: base put: class.
    Memory at: base + 8 put: sel.
    Memory at: base + 16 put: method.
    ^Memory at: base + 24 put: (Lisp at: ''mc-epoch'')
  ]
  SysRtObject class >> fixSymbolClasses [
    <lisp: ''fix-symbol-classes!''>
    | i |
    i := 0.
    [i < (Memory at: (Lisp at: ''sym-table'') + 16)] whileTrue: [(Memory at: (Memory at: (Lisp at: ''sym-table'') + 0) + (i * 8)) ifTrue: [self setOopClass: ((Memory at: (Memory at: (Lisp at: ''sym-table'') + 8) + (i * 8)) as: ''Oop'') c: (Lisp at: ''cls-symbol'')]. i := i + 1]
  ]
  SysRtObject class >> omInit: bytes [
    <lisp: ''om-init!''>
    <var: #behavior type: ''Oop''>
    <returns: ''Oop''>
    <var: #c type: ''Oop''>
    <var: #ac type: ''Oop''>
    | behavior ac i c |
    Lisp at: ''om-size'' put: bytes.
    Lisp at: ''om-base'' put: (self omPresetBase ifTrue: [self omPresetBase] ifFalse: [SysRtBase malloc: bytes]).
    Lisp at: ''om-other'' put: (self omPresetBase ifTrue: [self omPresetOther] ifFalse: [SysRtBase malloc: bytes]).
    Lisp call: ''heap-setup!'' with: (Lisp at: ''om-base'') with: bytes with: (Lisp at: ''om-base'').
    Lisp at: ''gc-count'' put: 0.
    Lisp at: ''next-oid'' put: 1.
    Lisp at: ''st-roots'' put: (SysRtBase vecNew).
    Lisp at: ''sym-table'' put: 0.
    Lisp at: ''st-globals'' put: 0.
    Lisp at: ''st-chartab'' put: 0.
    Lisp at: ''st-result'' put: 0.
    Lisp at: ''st-procs'' put: 0.
    Lisp at: ''ip-proc'' put: 0.
    Lisp at: ''st-in-vat'' put: 0.
    Lisp at: ''mc-data'' put: (self omPresetMc ifTrue: [self omPresetMc] ifFalse: [SysRtBase malloc: self mcSize * 32]).
    self fillWords: (Lisp at: ''mc-data'') end: (Lisp at: ''mc-data'') + (self mcSize * 32) v: 0.
    self mcFlush.
    Lisp at: ''st-nil'' put: (self oopAlloc: (0 as: ''Oop'') fmt: self fmtPtr n: 0).
    Lisp at: ''st-true'' put: (self oopAlloc: (0 as: ''Oop'') fmt: self fmtPtr n: 0).
    Lisp at: ''st-false'' put: (self oopAlloc: (0 as: ''Oop'') fmt: self fmtPtr n: 0).
    Lisp at: ''cls-object'' put: (self makeClass: ''Object'' super: (Lisp at: ''st-nil'') fmt: self fmtPtr fixed: 0).
    behavior := (self makeClass: ''Behavior'' super: (Lisp at: ''cls-object'') fmt: self fmtPtr fixed: self clsSlots) as: ''Oop''.
    Lisp at: ''cls-class'' put: (self makeClass: ''Class'' super: behavior fmt: self fmtPtr fixed: self clsSlots).
    Lisp at: ''cls-metaclass'' put: (self makeClass: ''Metaclass'' super: behavior fmt: self fmtPtr fixed: self clsSlots).
    self setOopClass: (self oopClass: behavior) c: (Lisp at: ''cls-metaclass'').
    self oopAtPut: (self oopClass: (Lisp at: ''cls-object'')) i: self clsSuper v: (Lisp at: ''cls-class'').
    self setOopClass: (self oopClass: (Lisp at: ''cls-object'')) c: (Lisp at: ''cls-metaclass'').
    self setOopClass: (self oopClass: (Lisp at: ''cls-class'')) c: (Lisp at: ''cls-metaclass'').
    self setOopClass: (self oopClass: (Lisp at: ''cls-metaclass'')) c: (Lisp at: ''cls-metaclass'').
    Lisp at: ''cls-undefined'' put: (self makeClass: ''UndefinedObject'' super: (Lisp at: ''cls-object'') fmt: self fmtPtr fixed: 0).
    Lisp at: ''cls-boolean'' put: (self makeClass: ''Boolean'' super: (Lisp at: ''cls-object'') fmt: self fmtPtr fixed: 0).
    Lisp at: ''cls-true'' put: (self makeClass: ''True'' super: (Lisp at: ''cls-boolean'') fmt: self fmtPtr fixed: 0).
    Lisp at: ''cls-false'' put: (self makeClass: ''False'' super: (Lisp at: ''cls-boolean'') fmt: self fmtPtr fixed: 0).
    Lisp at: ''cls-smallint'' put: (self makeClass: ''SmallInteger'' super: (self makeClass: ''Integer'' super: (self makeClass: ''Number'' super: (self makeClass: ''Magnitude'' super: (Lisp at: ''cls-object'') fmt: self fmtPtr fixed: 0) fmt: self fmtPtr fixed: 0) fmt: self fmtPtr fixed: 0) fmt: self fmtPtr fixed: 0).
    Lisp at: ''cls-float'' put: (self makeClass: ''Float'' super: (self classSuper: (self classSuper: (Lisp at: ''cls-smallint''))) fmt: self fmtPtr fixed: 0).
    Lisp at: ''cls-smallfloat'' put: (self makeClass: ''SmallFloat64'' super: (Lisp at: ''cls-float'') fmt: self fmtPtr fixed: 0).
    Lisp at: ''cls-boxedfloat'' put: (self makeClass: ''BoxedFloat64'' super: (Lisp at: ''cls-float'') fmt: self fmtWords fixed: 0).
    Lisp at: ''cls-lpi'' put: (self makeClass: ''LargePositiveInteger'' super: (self classSuper: (Lisp at: ''cls-smallint'')) fmt: self fmtBytes fixed: 0).
    Lisp at: ''cls-lni'' put: (self makeClass: ''LargeNegativeInteger'' super: (Lisp at: ''cls-lpi'') fmt: self fmtBytes fixed: 0).
    ac := (self makeClass: ''ArrayedCollection'' super: (self makeClass: ''SequenceableCollection'' super: (self makeClass: ''Collection'' super: (Lisp at: ''cls-object'') fmt: self fmtPtr fixed: 0) fmt: self fmtPtr fixed: 0) fmt: self fmtPtr fixed: 0) as: ''Oop''.
    Lisp at: ''cls-array'' put: (self makeClass: ''Array'' super: ac fmt: self fmtPtr fixed: 0).
    Lisp at: ''cls-string'' put: (self makeClass: ''String'' super: ac fmt: self fmtBytes fixed: 0).
    Lisp at: ''cls-symbol'' put: (self makeClass: ''Symbol'' super: (Lisp at: ''cls-string'') fmt: self fmtBytes fixed: 0).
    self fixSymbolClasses.
    Lisp at: ''cls-bytearray'' put: (self makeClass: ''ByteArray'' super: ac fmt: self fmtBytes fixed: 0).
    Lisp at: ''cls-method'' put: (self makeClass: ''CompiledMethod'' super: (Lisp at: ''cls-object'') fmt: self fmtPtr fixed: 12).
    Lisp at: ''cls-context'' put: (self makeClass: ''Context'' super: (Lisp at: ''cls-object'') fmt: self fmtPtr fixed: 6).
    Lisp at: ''cls-block'' put: (self makeClass: ''BlockClosure'' super: (Lisp at: ''cls-object'') fmt: self fmtPtr fixed: 4).
    Lisp at: ''cls-assoc'' put: (self makeClass: ''Association'' super: (Lisp at: ''cls-object'') fmt: self fmtPtr fixed: 2).
    Lisp at: ''cls-character'' put: (self makeClass: ''Character'' super: (self classSuper: (self classSuper: (self classSuper: (Lisp at: ''cls-smallint'')))) fmt: self fmtPtr fixed: 1).
    Lisp call: ''install-block-prims!''.
    Lisp call: ''install-prims!''.
    self setOopClass: (Lisp at: ''st-nil'') c: (Lisp at: ''cls-undefined'').
    self setOopClass: (Lisp at: ''st-true'') c: (Lisp at: ''cls-true'').
    self setOopClass: (Lisp at: ''st-false'') c: (Lisp at: ''cls-false'').
    self globalsInit.
    self registerClasses.
    Lisp at: ''st-chartab'' put: (self arrayNew: 256).
    i := 0.
    [i < 256] whileTrue: [c := (self newInstance: (Lisp at: ''cls-character'')) as: ''Oop''. self oopAtPut: c i: 0 v: (self stInt: i). self oopAtPut: (Lisp at: ''st-chartab'') i: i v: c. i := i + 1].
    ^(Lisp at: ''st-nil'')
  ]
  SysRtObject class >> registerClasses [
    <lisp: ''register-classes!''>
    | integer ac |
    self globalDefine: ''Object'' value: (Lisp at: ''cls-object'').
    self globalDefine: ''Class'' value: (Lisp at: ''cls-class'').
    self globalDefine: ''Behavior'' value: (self classSuper: (Lisp at: ''cls-class'')).
    self globalDefine: ''Metaclass'' value: (Lisp at: ''cls-metaclass'').
    self globalDefine: ''UndefinedObject'' value: (Lisp at: ''cls-undefined'').
    self globalDefine: ''Boolean'' value: (Lisp at: ''cls-boolean'').
    self globalDefine: ''True'' value: (Lisp at: ''cls-true'').
    self globalDefine: ''False'' value: (Lisp at: ''cls-false'').
    self globalDefine: ''SmallInteger'' value: (Lisp at: ''cls-smallint'').
    self globalDefine: ''Float'' value: (Lisp at: ''cls-float'').
    self globalDefine: ''SmallFloat64'' value: (Lisp at: ''cls-smallfloat'').
    self globalDefine: ''BoxedFloat64'' value: (Lisp at: ''cls-boxedfloat'').
    self globalDefine: ''LargePositiveInteger'' value: (Lisp at: ''cls-lpi'').
    self globalDefine: ''LargeNegativeInteger'' value: (Lisp at: ''cls-lni'').
    self globalDefine: ''Array'' value: (Lisp at: ''cls-array'').
    self globalDefine: ''String'' value: (Lisp at: ''cls-string'').
    self globalDefine: ''Symbol'' value: (Lisp at: ''cls-symbol'').
    self globalDefine: ''ByteArray'' value: (Lisp at: ''cls-bytearray'').
    self globalDefine: ''CompiledMethod'' value: (Lisp at: ''cls-method'').
    self globalDefine: ''Context'' value: (Lisp at: ''cls-context'').
    self globalDefine: ''BlockClosure'' value: (Lisp at: ''cls-block'').
    self globalDefine: ''Association'' value: (Lisp at: ''cls-assoc'').
    self globalDefine: ''Character'' value: (Lisp at: ''cls-character'').
    integer := self classSuper: (Lisp at: ''cls-smallint'').
    self globalDefine: ''Integer'' value: integer.
    self globalDefine: ''Number'' value: (self classSuper: integer).
    self globalDefine: ''Magnitude'' value: (self classSuper: (self classSuper: integer)).
    ac := self classSuper: (Lisp at: ''cls-array'').
    self globalDefine: ''ArrayedCollection'' value: ac.
    self globalDefine: ''SequenceableCollection'' value: (self classSuper: ac).
    self globalDefine: ''Collection'' value: (self classSuper: (self classSuper: ac)).
    self nameIvars: (Lisp at: ''cls-assoc'') names: ''key value''.
    self nameIvars: (Lisp at: ''cls-character'') names: ''value''.
    self nameIvars: (Lisp at: ''cls-method'') names: ''numArgs numTemps stackSize literals bytecodes selector methodClass primitive source lines tempNames jitState''.
    self nameIvars: (Lisp at: ''cls-context'') names: ''sender pc sp method receiver outer''.
    ^self nameIvars: (Lisp at: ''cls-block'') names: ''outerContext method receiver selector''
  ]
  SysRtObject class >> nameIvars: c names: names [
    <lisp: ''name-ivars!''>
    <arg: #c type: ''Oop''>
    <var: #arr type: ''Oop''>
    | arr i k start |
    arr := (self arrayNew: (self classFixed: c)) as: ''Oop''.
    i := 0.
    k := 0.
    start := 0.
    [Memory u8At: names + i] whileTrue: [(Memory u8At: names + i) = 32 ifTrue: [self oopAtPut: arr i: k v: (self stSymbolN: names + start n: i - start). k := k + 1. start := i + 1]. i := i + 1].
    self oopAtPut: arr i: k v: (self stSymbolN: names + start n: i - start).
    ^self oopAtPut: c i: self clsIvars v: (Lisp call: ''frozen-table'' with: arr)
  ]
  SysRtObject class >> stSymbolN: s n: n [
    <lisp: ''st-symbol-n''>
    <returns: ''Oop''>
    | b |
    b := SysRtBase sbNew.
    SysRtBase sbPutn: b p: s k: n.
    ^self stSymbol: (SysRtBase sbStr: b)
  ]
  SysRtObject class >> isImm: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^o bitAnd: 3
  ]
  SysRtObject class >> oopFmt: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(Memory at: o + 16) bitAnd: 3
  ]
  SysRtObject class >> oopAt: o i: i [
    <inline>
    <arg: #o type: ''Oop''>
    <returns: ''Oop''>
    ^(Memory at: o + ((i + 3) * 8)) as: ''Oop''
  ]
  SysRtObject class >> stBool: b [
    <inline>
    <returns: ''Oop''>
    ^b ifTrue: [Lisp at: ''st-true''] ifFalse: [Lisp at: ''st-false'']
  ]
  SysRtObject class >> isPtr: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(o bitAnd: 3) not
  ]
  SysRtObject class >> isInt: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^o bitAnd: 1
  ]
  SysRtObject class >> oopByteAt: o i: i [
    <inline>
    <arg: #o type: ''Oop''>
    ^Memory u8At: (o + 24) + i
  ]
  SysRtObject class >> ctxAtPut: o i: i v: v [
    <inline>
    <barrier>
    <arg: #o type: ''Oop''>
    <arg: #v type: ''Oop''>
    ^Memory at: o + ((i + 3) * 8) put: v
  ]
  SysRtObject class >> max: a b: b [
    <inline>
    ^a > b ifTrue: [a] ifFalse: [b]
  ]
  SysRtObject class >> intVal: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^o >> 1
  ]
  SysRtObject class >> arg: argc i: i [
    <inline>
    <returns: ''Oop''>
    ^self oopAt: (Lisp at: ''ip-ctx'') i: (self argSlot: argc i: i)
  ]
  SysRtObject class >> argSlot: argc i: i [
    <inline>
    ^(Lisp at: ''ip-sp'') - ((argc - i) + 1)
  ]
  SysRtObject class >> push: v [
    <arg: #v type: ''Oop''>
    self ctxAtPut: (Lisp at: ''ip-ctx'') i: (Lisp at: ''ip-sp'') v: v.
    Lisp at: ''ip-sp'' put: (Lisp at: ''ip-sp'') + 1
  ]
  SysRtObject class >> oopSize: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(Memory at: o + 16) >> 8
  ]
  SysRtObject class >> min: a b: b [
    <inline>
    ^a < b ifTrue: [a] ifFalse: [b]
  ]
  SysRtObject class >> isFloat: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(o bitAnd: 7) = 2
  ]
  SysRtObject class >> oopClass: o [
    <inline>
    <arg: #o type: ''Oop''>
    <returns: ''Oop''>
    ^(o bitAnd: 3) = 0 ifTrue: [(Memory at: o) as: ''Oop''] ifFalse: [(o bitAnd: 1) = 1 ifTrue: [Lisp at: ''cls-smallint''] ifFalse: [Lisp at: ''cls-smallfloat'']]
  ]
  SysRtObject class >> oopByteAtPut: o i: i v: v [
    <inline>
    <arg: #o type: ''Oop''>
    ^Memory u8At: (o + 24) + i put: v
  ]
  SysRtObject class >> stInt: n [
    <inline>
    <returns: ''Oop''>
    ^((n << 1) bitOr: 1) as: ''Oop''
  ]
  SysRtObject class >> primReturn: argc v: v [
    <inline>
    <arg: #v type: ''Oop''>
    Lisp at: ''ip-sp'' put: (Lisp at: ''ip-sp'') - (argc + 1).
    self push: v.
    ^1
  ]
  SysRtObject class >> clsSlots [ <constant> ^9 ]
  SysRtObject class >> clsFormat [ <constant> ^2 ]
  SysRtObject class >> clsFixed [ <constant> ^3 ]
  SysRtObject class >> dbVector [ <constant> ^9 ]
  SysRtObject class >> mcSize [ <constant> ^2048 ]
  SysRtObject class >> clsIvars [ <constant> ^6 ]
  SysRtObject class >> fmtBytes [ <constant> ^1 ]
  SysRtObject class >> omPresetMc [ <constant> ^0 ]
  SysRtObject class >> floatLowMask [ <constant> ^9007199254740991 ]
  SysRtObject class >> clsThis [ <constant> ^5 ]
  SysRtObject class >> clsMethods [ <constant> ^1 ]
  SysRtObject class >> fmtPtr [ <constant> ^0 ]
  SysRtObject class >> fmtWords [ <constant> ^2 ]
  SysRtObject class >> metaWatched [ <constant> ^64 ]
  SysRtObject class >> clsName [ <constant> ^4 ]
  SysRtObject class >> omPresetBase [ <constant> ^0 ]
  SysRtObject class >> clsSuper [ <constant> ^0 ]
  SysRtObject class >> clsMcount [ <constant> ^8 ]
  SysRtObject class >> omPresetOther [ <constant> ^0 ]
  SysRtObject class >> findClass: name [
    <lisp: ''find-class''>
    <returns: ''Oop''>
    | a v |
    a := Lisp call: ''global-find'' with: name.
    a ifTrue: [v := self oopAt: a i: 1. ((self isPtr: v) and: [(self oopClass: (self oopClass: v)) = (Lisp at: ''cls-metaclass'')]) ifTrue: [^v]. ^(0) as: ''Oop''].
    ^(0) as: ''Oop''
  ]
  SysRtObject class >> probeLookupMiss: _class _sel: _sel _method: _method [
    <lisp: ''probe-lookup-miss!''>
    <noinline>
    "point de sonde (16-probes.lisp) : appelé, jamais inliné ; une sonde change son entrée en saut"
    ^0
  ]
  SysRtObject class >> oopClassOf: o [
    <lisp: ''oop-class''>
    <arg: #o type: ''Oop''>
    <returns: ''Oop''>
    ^self oopClass: o
  ]

  SysRtObject class >> isYoung: v [
    <inline>
    <arg: #v type: ''Oop''>
    ^(v >= (Lisp at: ''nur-lo'')) and: [(v < (Lisp at: ''nur-hi'')) and: [self isPtr: v]]
  ]
  SysRtObject class >> classDefine: name super: super2 [
    <lisp: ''class-define!''>
    <returns: ''Oop''>
    <arg: #super2 type: ''Oop''>
    | c n sv arr i |
    c := Lisp call: ''make-class'' with: name with: super2 with: (Lisp call: ''class-fmt'' with: super2) with: (Lisp call: ''class-fixed'' with: super2).
    n := Lisp call: ''class-fixed'' with: super2.
    sv := self oopAt: super2 i: self clsIvars.
    arr := 0.
    i := 0.
    arr := Lisp call: ''array-new'' with: n.
    [i < (self min: n b: (self oopSize: sv))] whileTrue: [self oopAtPut: arr i: i v: (self oopAt: sv i: i). i := i + 1].
    self oopAtPut: c i: self clsIvars v: (Lisp call: ''frozen-table'' with: arr).
    ^c
  ]
  SysRtObject class >> classAddIvars: c all: all [
    <lisp: ''class-add-ivars!''>
    <arg: #c type: ''Oop''>
    | names i |
    names := SysRtBase vecNew.
    i := 0.
    [i < (Memory at: all + 8)] whileTrue: [(self ivarNamed: (self oopAt: c i: self clsIvars) name: (SysRtBase vecGet: all i: i)) < 0 ifTrue: [SysRtBase vecPush: names x: (SysRtBase vecGet: all i: i)]. i := i + 1].
    (Memory at: names + 8) = 0 ifTrue: [^1].
    ((self oopClass: c) = (Lisp at: ''cls-metaclass'') or: [Lisp call: ''shape-fixed?'' with: c]) ifTrue: [^0].
    (Lisp call: ''class-used?'' with: c) not ifTrue: [self classAddIvarsNew: c names: names. ^1].
    ((Lisp call: ''class-some-subclass'' with: c) or: [(Lisp call: ''class-fmt'' with: c) ~= self fmtPtr]) ifTrue: [^0].
    ^self classGrow: c names: names
  ]
  SysRtObject class >> classCvarOwn: c name: name [
    <lisp: ''class-cvar-own''>
    <var: #found type: ''Oop''>
    <arg: #c type: ''Oop''>
    <returns: ''Oop''>
    | d i found |
    d := self oopAt: c i: self clsCvars.
    i := 0.
    found := (0) as: ''Oop''.
    [d ~= (Lisp at: ''st-nil'') and: [i < (self oopSize: d)]] whileTrue: [(Lisp call: ''st-str='' with: (self oopAt: (self oopAt: d i: i) i: 0) with: name) ifTrue: [found := self oopAt: d i: i]. i := i + 1].
    ^found
  ]
  SysRtObject class >> classAddCvar: c name: name [
    <lisp: ''class-add-cvar!''>
    <returns: ''Oop''>
    <arg: #c type: ''Oop''>
    | a old n i arr na |
    a := self classCvarOwn: c name: name.
    a ifTrue: [^(a) as: ''Oop''].
    old := self oopAt: c i: self clsCvars.
    n := 0.
    i := 0.
    old ~= (Lisp at: ''st-nil'') ifTrue: [n := self oopSize: old].
    arr := Lisp call: ''array-new'' with: n + 1.
    na := Lisp call: ''st-assoc'' with: (Lisp call: ''st-symbol'' with: name) with: (Lisp at: ''st-nil'').
    [i < n] whileTrue: [self oopAtPut: arr i: i v: (self oopAt: old i: i). i := i + 1].
    self oopAtPut: arr i: n v: na.
    self oopAtPut: c i: self clsCvars v: (Lisp call: ''frozen-table'' with: arr).
    ^na
  ]
  SysRtObject class >> ivarNamed: arr name: name [
    <lisp: ''ivar-named''>
    <arg: #arr type: ''Oop''>
    | i found |
    i := 0.
    found := -1.
    [i < (self oopSize: arr)] whileTrue: [(Lisp call: ''st-str='' with: (self oopAt: arr i: i) with: name) ifTrue: [found := i]. i := i + 1].
    ^found
  ]
  SysRtObject class >> classAddIvarsNew: c names: names [
    <lisp: ''class-add-ivars-new!''>
    <arg: #c type: ''Oop''>
    | old n fixed i arr |
    old := self oopAt: c i: self clsIvars.
    n := Memory at: names + 8.
    fixed := Lisp call: ''class-fixed'' with: c.
    i := 0.
    arr := Lisp call: ''array-new'' with: fixed + n.
    [i < (self oopSize: old)] whileTrue: [self oopAtPut: arr i: i v: (self oopAt: old i: i). i := i + 1].
    i := 0.
    [i < n] whileTrue: [self oopAtPut: arr i: fixed + i v: (Lisp call: ''st-symbol'' with: (SysRtBase vecGet: names i: i)). i := i + 1].
    self oopAtPut: c i: self clsIvars v: (Lisp call: ''frozen-table'' with: arr).
    ^self oopAtPut: c i: self clsFixed v: (self stInt: fixed + n)
  ]
  SysRtObject class >> classGrow: c0 names: names [
    <lisp: ''class-grow!''>
    <arg: #c0 type: ''Oop''>
    | n fixed ri c old arr map sp specs i |
    n := Memory at: names + 8.
    fixed := Lisp call: ''class-fixed'' with: c0.
    ri := Memory at: (Lisp at: ''st-roots'') + 8.
    Lisp call: ''root-add!'' with: c0.
    Lisp call: ''gc-ensure!'' with: (4096 + (16 * (fixed + n))) + (64 * n).
    c := Lisp call: ''root-get'' with: ri.
    Memory at: (Lisp at: ''st-roots'') + 8 put: ri.
    old := self oopAt: c i: self clsIvars.
    arr := Lisp call: ''array-new'' with: fixed + n.
    map := Lisp call: ''array-new'' with: fixed + n.
    sp := Lisp call: ''array-new'' with: 4.
    specs := Lisp call: ''array-new'' with: 1.
    i := 0.
    [i < (fixed + n)] whileTrue: [self oopAtPut: arr i: i v: (i < fixed ifTrue: [self oopAt: old i: i] ifFalse: [Lisp call: ''st-symbol'' with: (SysRtBase vecGet: names i: i - fixed)]). self oopAtPut: map i: i v: (self stInt: (i < fixed ifTrue: [i] ifFalse: [-1])). i := i + 1].
    self oopAtPut: sp i: 0 v: c.
    self oopAtPut: sp i: 1 v: arr.
    self oopAtPut: sp i: 2 v: map.
    self oopAtPut: sp i: 3 v: (Lisp at: ''st-nil'').
    self oopAtPut: specs i: 0 v: sp.
    (Lisp call: ''reshape!'' with: specs) < 0 ifTrue: [^0].
    ^1
  ]
  SysRtObject class >> clsCvars [ <constant> ^7 ]

]' ]
  "47-reflect.lisp : réflexion (changement de forme, become, retrait de méthodes, parcours du tas, primitives atomiques et de la base objet) ; étape 8 (#308) ; become-copy, activate-from-array! et run-prim4-in! ajoutées à l''étape 10a (#310)"
  SysRuntime class >> reflectSource [ ^'SysModule subclass: SysRtReflect [
  SysRtReflect class >> asciiFold: c [
    <lisp: ''ascii-fold''>
    (c >= 65 and: [c <= 90]) ifTrue: [^c + 32].
    ^c
  ]
  SysRtReflect class >> ciFind: a n: n b: b m: m [
    <lisp: ''ci-find''>
    <arg: #b type: ''Oop''>
    <arg: #a type: ''Oop''>
    | i found last b0 j |
    i := 0.
    found := 0.
    last := n - m.
    b0 := self asciiFold: (Memory u8At: b).
    [found = 0 and: [i <= last]] whileTrue: [(self asciiFold: (Memory u8At: a + i)) = b0 ifTrue: [j := 1. [j < m and: [(self asciiFold: (Memory u8At: (a + i) + j)) = (self asciiFold: (Memory u8At: b + j))]] whileTrue: [j := j + 1]. j = m ifTrue: [found := i + 1]]. i := i + 1].
    ^found
  ]
  SysRtReflect class >> compileErrorArray: line msg: msg [
    <lisp: ''compile-error-array''>
    <returns: ''Oop''>
    | a s |
    a := Lisp call: ''array-new'' with: 2.
    Lisp call: ''oop-at-put!'' with: a with: 0 with: (self stInt: line).
    s := Lisp call: ''st-string'' with: (msg = 0 ifTrue: [''compile error''] ifFalse: [msg]).
    Lisp call: ''oop-at-put!'' with: a with: 1 with: s.
    ^a
  ]
  SysRtReflect class >> isGlobalClass: v [
    <lisp: ''global-class?''>
    <arg: #v type: ''Oop''>
    ^(self isPtr: v) and: [(v ~= (Lisp at: ''st-nil'')) and: [(self oopClass: (self oopClass: v)) = (Lisp at: ''cls-metaclass'')]]
  ]
  SysRtReflect class >> valueClass: v [
    <lisp: ''value-class''>
    <returns: ''Oop''>
    <arg: #v type: ''Oop''>
    ^self oopClass: v
  ]
  SysRtReflect class >> instSize: o [
    <lisp: ''inst-size''>
    <arg: #o type: ''Oop''>
    ((self isImm: o) or: [(self oopFmt: o) ~= self fmtPtr]) ifTrue: [^0].
    ^self min: (Lisp call: ''class-fixed'' with: (self oopClass: o)) b: (self oopSize: o)
  ]
  SysRtReflect class >> classRemoveMethod: c sel: sel [
    <lisp: ''class-remove-method!''>
    <arg: #c type: ''Oop''>
    <arg: #sel type: ''Oop''>
    | d found n i s |
    d := self oopAt: c i: self clsMethods.
    found := 0.
    d ~= (Lisp at: ''st-nil'') ifTrue: [n := self oopSize: d. i := 0. Lisp call: ''oop-at-put!'' with: c with: self clsMethods with: (Lisp call: ''frozen-table'' with: (Lisp call: ''array-new'' with: n)). Lisp call: ''oop-at-put!'' with: c with: self clsMcount with: (self stInt: 0). [i < n] whileTrue: [s := self oopAt: d i: i. s ~= (Lisp at: ''st-nil'') ifTrue: [s = sel ifTrue: [found := 1. Lisp call: ''class-gen-bump!''] ifFalse: [Lisp call: ''class-add-method!'' with: c with: s with: (self oopAt: d i: i + 1)]]. i := i + 2]].
    Lisp call: ''mc-flush!''.
    Lisp call: ''opt-invalidate-selector!'' with: sel.
    ^found
  ]
  SysRtReflect class >> stNamesArray: v [
    <lisp: ''st-names-array''>
    <returns: ''Oop''>
    | a i |
    a := Lisp call: ''array-new'' with: (Memory at: v + 8).
    i := 0.
    [i < (Memory at: v + 8)] whileTrue: [Lisp call: ''oop-at-put!'' with: a with: i with: (Lisp call: ''st-string'' with: (SysRtBase vecGet: v i: i)). i := i + 1].
    ^a
  ]
  SysRtReflect class >> stStringOrNil: s [
    <lisp: ''st-string-or-nil''>
    <returns: ''Oop''>
    s ifTrue: [^Lisp call: ''st-string'' with: s].
    ^(Lisp at: ''st-nil'')
  ]
  SysRtReflect class >> modelClassItem: n [
    <lisp: ''model-class-item''>
    <returns: ''Oop''>
    | items ivars cvars meths i it j r ca ma j2 c p m p2 |
    items := Memory at: n + 24.
    ivars := SysRtBase vecNew.
    cvars := SysRtBase vecNew.
    meths := SysRtBase vecNew.
    i := 0.
    [i < (Memory at: items + 8)] whileTrue: [it := SysRtBase vecGet: items i: i. (Memory at: it + 0) = (Lisp at: ''n-ivars'') ifTrue: [j := 0. [j < (Memory at: (Memory at: it + 8) + 8)] whileTrue: [SysRtBase vecPush: ivars x: (SysRtBase vecGet: (Memory at: it + 8) i: j). j := j + 1]] ifFalse: [(Memory at: it + 0) = (Lisp at: ''n-cvar'') ifTrue: [SysRtBase vecPush: cvars x: it] ifFalse: [(Memory at: it + 0) = (Lisp at: ''n-method'') ifTrue: [SysRtBase vecPush: meths x: it]]]. i := i + 1].
    r := Lisp call: ''array-new'' with: 8.
    ca := Lisp call: ''array-new'' with: (Memory at: cvars + 8).
    ma := Lisp call: ''array-new'' with: (Memory at: meths + 8).
    j2 := 0.
    Lisp call: ''oop-at-put!'' with: r with: 0 with: (Lisp call: ''st-symbol'' with: ''class'').
    Lisp call: ''oop-at-put!'' with: r with: 1 with: (self stInt: (Memory at: n + 32)).
    Lisp call: ''oop-at-put!'' with: r with: 2 with: (self stStringOrNil: (Memory at: n + 8)).
    Lisp call: ''oop-at-put!'' with: r with: 3 with: (Lisp call: ''st-string'' with: (Memory at: n + 16)).
    Lisp call: ''oop-at-put!'' with: r with: 4 with: (self stNamesArray: ivars).
    [j2 < (Memory at: cvars + 8)] whileTrue: [c := SysRtBase vecGet: cvars i: j2. p := Lisp call: ''array-new'' with: 2. Lisp call: ''oop-at-put!'' with: p with: 0 with: (Lisp call: ''st-string'' with: (Memory at: c + 8)). Lisp call: ''oop-at-put!'' with: p with: 1 with: (self stStringOrNil: (Memory at: c + 56)). Lisp call: ''oop-at-put!'' with: ca with: j2 with: p. j2 := j2 + 1].
    j2 := 0.
    [j2 < (Memory at: meths + 8)] whileTrue: [m := SysRtBase vecGet: meths i: j2. p2 := Lisp call: ''array-new'' with: 3. Lisp call: ''oop-at-put!'' with: p2 with: 0 with: (self stBool: ((Memory at: n + 32) = 2 or: [(Memory at: m + 48) = 1])). Lisp call: ''oop-at-put!'' with: p2 with: 1 with: (Lisp call: ''st-symbol'' with: (Memory at: m + 8)). Lisp call: ''oop-at-put!'' with: p2 with: 2 with: (self stStringOrNil: (Memory at: m + 56)). Lisp call: ''oop-at-put!'' with: ma with: j2 with: p2. j2 := j2 + 1].
    Lisp call: ''oop-at-put!'' with: r with: 5 with: ca.
    Lisp call: ''oop-at-put!'' with: r with: 6 with: ma.
    Lisp call: ''oop-at-put!'' with: r with: 7 with: (self stStringOrNil: (Memory at: n + 40)).
    ^r
  ]
  SysRtReflect class >> modelErrorArray: line msg: msg [
    <lisp: ''model-error-array''>
    <returns: ''Oop''>
    | e |
    e := Lisp call: ''array-new'' with: 3.
    Lisp call: ''oop-at-put!'' with: e with: 0 with: (Lisp call: ''st-symbol'' with: ''error'').
    Lisp call: ''oop-at-put!'' with: e with: 1 with: (self stInt: line).
    Lisp call: ''oop-at-put!'' with: e with: 2 with: (Lisp call: ''st-string'' with: (msg = 0 ifTrue: [''syntax error''] ifFalse: [msg])).
    ^e
  ]
  SysRtReflect class >> isReshapeSpecOk: sp [
    <lisp: ''reshape-spec-ok?''>
    <arg: #sp type: ''Oop''>
    | m i ok old v |
    ^(Lisp call: ''ptr-array?'' with: sp) and: [((self oopSize: sp) = 4) and: [(Lisp call: ''class-obj?'' with: (self oopAt: sp i: 0)) and: [((self oopClass: (self oopAt: sp i: 0)) ~= (Lisp at: ''cls-metaclass'')) and: [((Lisp call: ''shape-fixed?'' with: (self oopAt: sp i: 0)) not) and: [((Lisp call: ''class-fmt'' with: (self oopAt: sp i: 0)) = self fmtPtr) and: [(Lisp call: ''ptr-array?'' with: (self oopAt: sp i: 1)) and: [(Lisp call: ''ptr-array?'' with: (self oopAt: sp i: 2)) and: [((self oopSize: (self oopAt: sp i: 1)) = (self oopSize: (self oopAt: sp i: 2))) and: [((self oopAt: sp i: 3) = (Lisp at: ''st-nil'') or: [(Lisp call: ''class-obj?'' with: (self oopAt: sp i: 3)) and: [((self oopClass: (self oopAt: sp i: 3)) ~= (Lisp at: ''cls-metaclass'')) and: [(Lisp call: ''vf-inherits?'' with: (self oopAt: sp i: 3) with: (self oopAt: sp i: 0)) not]]]) and: [m := self oopAt: sp i: 2. i := 0. ok := 1. old := Lisp call: ''class-fixed'' with: (self oopAt: sp i: 0). [i < (self oopSize: m)] whileTrue: [v := self oopAt: m i: i. ((self isInt: v) and: [((self intVal: v) >= -1) and: [(self intVal: v) < old]]) not ifTrue: [ok := 0]. i := i + 1]. ok]]]]]]]]]]
  ]
  SysRtReflect class >> isReshapeSpecsOk: specs [
    <lisp: ''reshape-specs-ok?''>
    <arg: #specs type: ''Oop''>
    | i ok |
    ^(Lisp call: ''ptr-array?'' with: specs) and: [i := 0. ok := 1. [i < (self oopSize: specs)] whileTrue: [(self isReshapeSpecOk: (self oopAt: specs i: i)) not ifTrue: [ok := 0]. i := i + 1]. ok]
  ]
  SysRtReflect class >> reshapeIndex: specs c: c [
    <lisp: ''reshape-index''>
    <arg: #specs type: ''Oop''>
    | i r |
    i := 0.
    r := -1.
    [r < 0 and: [i < (self oopSize: specs)]] whileTrue: [(self oopAt: (self oopAt: specs i: i) i: 0) = c ifTrue: [r := i]. i := i + 1].
    ^r
  ]
  SysRtReflect class >> reshapeBytes: o sp: sp [
    <lisp: ''reshape-bytes''>
    <arg: #sp type: ''Oop''>
    <arg: #o type: ''Oop''>
    ^24 + (8 * ((self oopSize: (self oopAt: sp i: 1)) + ((self oopSize: o) - (Lisp call: ''class-fixed'' with: (self oopAt: sp i: 0)))))
  ]
  SysRtReflect class >> reshapeOne: o sp: sp [
    <lisp: ''reshape-one!''>
    <arg: #sp type: ''Oop''>
    <arg: #o type: ''Oop''>
    | c m nf of i nw k |
    c := self oopAt: sp i: 0.
    m := self oopAt: sp i: 2.
    nf := self oopSize: (self oopAt: sp i: 1).
    of := Lisp call: ''class-fixed'' with: c.
    i := 0.
    nw := Lisp call: ''oop-alloc'' with: c with: self fmtPtr with: nf + ((self oopSize: o) - of).
    Memory at: nw + 8 put: (Memory at: o + 8).
    [i < nf] whileTrue: [k := self intVal: (self oopAt: m i: i). k >= 0 ifTrue: [Lisp call: ''oop-at-put!'' with: nw with: i with: (self oopAt: o i: k)]. i := i + 1].
    i := 0.
    [i < ((self oopSize: o) - of)] whileTrue: [Lisp call: ''oop-at-put!'' with: nw with: nf + i with: (self oopAt: o i: of + i). i := i + 1].
    ^Lisp call: ''mark-replaced!'' with: o with: nw
  ]
  SysRtReflect class >> reshape: specsIn [
    <lisp: ''reshape!''>
    <arg: #specsIn type: ''Oop''>
    | ri r |
    ri := Memory at: (Lisp at: ''st-roots'') + 8.
    Lisp call: ''root-add!'' with: specsIn.
    (Lisp at: ''gc-phase'') = 2 ifTrue: [Lisp call: ''gc-sweep-step!'' with: (Lisp at: ''sth-end'')].
    r := self reshapeCollected: (Lisp call: ''root-get'' with: ri).
    r < 0 ifTrue: [Lisp call: ''gc-full!''. r := self reshapeCollected: (Lisp call: ''root-get'' with: ri)].
    Memory at: (Lisp at: ''st-roots'') + 8 put: ri.
    ^r
  ]
  SysRtReflect class >> reshapeCollected: specs [
    <lisp: ''reshape-collected!''>
    <arg: #specs type: ''Oop''>
    <var: #x2 type: ''Oop''>
    <var: #x type: ''Oop''>
    | need j x count i j2 x2 sp c |
    need := 0.
    (Lisp at: ''reshape-found'') = 0 ifTrue: [Lisp at: ''reshape-found'' put: (SysRtBase vecNew)].
    Memory at: (Lisp at: ''reshape-found'') + 8 put: 0.
    self reshapeScan: specs lo: (Lisp at: ''sth-base'') hi: (Lisp at: ''sth-end'') old: 1.
    self reshapeScan: specs lo: (Lisp at: ''eden-base'') hi: (Lisp at: ''om-free'') old: 0.
    self reshapeScan: specs lo: (Lisp at: ''surv-from'') hi: (Lisp at: ''surv-free'') old: 0.
    j := 0.
    [j < (Memory at: (Lisp at: ''reshape-found'') + 8)] whileTrue: [x := (SysRtBase vecGet: (Lisp at: ''reshape-found'') i: j) as: ''Oop''. need := need + (self reshapeBytes: x sp: (self oopAt: specs i: (self reshapeIndex: specs c: (Memory at: x)))). j := j + 1].
    (Lisp call: ''gc-free-bytes'') < (need + 8192) ifTrue: [^-1].
    count := 0.
    i := 0.
    j2 := 0.
    [j2 < (Memory at: (Lisp at: ''reshape-found'') + 8)] whileTrue: [x2 := (SysRtBase vecGet: (Lisp at: ''reshape-found'') i: j2) as: ''Oop''. self reshapeOne: x2 sp: (self oopAt: specs i: (self reshapeIndex: specs c: (Memory at: x2))). count := count + 1. j2 := j2 + 1].
    Memory at: (Lisp at: ''reshape-found'') + 8 put: 0.
    [i < (self oopSize: specs)] whileTrue: [sp := self oopAt: specs i: i. c := self oopAt: sp i: 0. Lisp call: ''oop-at-put!'' with: c with: self clsIvars with: (Lisp call: ''frozen-table'' with: (self oopAt: sp i: 1)). Lisp call: ''oop-at-put!'' with: c with: self clsFixed with: (self stInt: (self oopSize: (self oopAt: sp i: 1))). (self oopAt: sp i: 3) ~= (Lisp at: ''st-nil'') ifTrue: [Lisp call: ''class-gen-bump!''. Lisp call: ''oop-at-put!'' with: c with: self clsSuper with: (self oopAt: sp i: 3). Lisp call: ''oop-at-put!'' with: (self oopClass: c) with: self clsSuper with: (self oopClass: (self oopAt: sp i: 3))]. i := i + 1].
    (self isReshapeLazyOk: specs) ifTrue: [self fwdForwardLazily] ifFalse: [Lisp call: ''gc-full!''].
    Lisp call: ''opt-unlink-all!''.
    Lisp call: ''mc-flush!''.
    ^count
  ]
  SysRtReflect class >> reshapeScan: specs lo: lo hi: hi old: old [
    <lisp: ''reshape-scan!''>
    <var: #one type: ''Oop''>
    <arg: #specs type: ''Oop''>
    | o one c meta |
    o := lo.
    one := (self oopSize: specs) = 1 ifTrue: [self oopAt: (self oopAt: specs i: 0) i: 0] ifFalse: [0 as: ''Oop''].
    [o < hi] whileTrue: [(old and: [(o = (Lisp at: ''ol-free'')) and: [(Lisp at: ''ol-free'') < (Lisp at: ''ol-limit'')]]) ifTrue: [o := (Lisp at: ''ol-limit'')] ifFalse: [c := Memory at: o. (old and: [c = 1]) ifTrue: [o := o + 8] ifFalse: [meta := Memory at: o + 16. (one ifTrue: [c = one] ifFalse: [(self reshapeIndex: specs c: c) >= 0]) ifTrue: [(meta bitAnd: 3) ~= self fmtFree ifTrue: [SysRtBase vecPush: (Lisp at: ''reshape-found'') x: o]]. o := o + (8 * (3 + ((meta bitAnd: 3) = self fmtBytes ifTrue: [((meta >> 8) + 7) >> 3] ifFalse: [meta >> 8])))]]]
  ]
  SysRtReflect class >> isReshapeLazyOk: specs [
    <lisp: ''reshape-lazy-ok?''>
    <arg: #specs type: ''Oop''>
    | i ok pc sc |
    i := 0.
    ok := 1.
    pc := Lisp call: ''find-class'' with: ''Process''.
    sc := Lisp call: ''find-class'' with: ''Semaphore''.
    [i < (self oopSize: specs)] whileTrue: [(self isFwdClassOk: (self oopAt: (self oopAt: specs i: i) i: 0) pc: pc sc: sc) not ifTrue: [ok := 0]. i := i + 1].
    ^ok
  ]
  SysRtReflect class >> isHashCopyable: o [
    <lisp: ''hash-copyable?''>
    <arg: #o type: ''Oop''>
    ^(o = (Lisp at: ''st-nil'') or: [(o = (Lisp at: ''st-true'')) or: [(o = (Lisp at: ''st-false'')) or: [(Lisp call: ''class-obj?'' with: o) or: [Lisp call: ''frozen?'' with: o]]]]) not
  ]
  SysRtReflect class >> becomeForward: olds news: news [
    <lisp: ''become-forward!''>
    <arg: #olds type: ''Oop''>
    <arg: #news type: ''Oop''>
    | i allYoung lazy inPerm |
    Lisp call: ''by-settle!''.
    i := 0.
    allYoung := 1.
    lazy := self isFwdLazyOk: olds news: news.
    inPerm := 0.
    [i < (self oopSize: olds)] whileTrue: [((Memory at: (self oopAt: olds i: i) + 16) bitAnd: self metaReplaced) not ifTrue: [(self isYoung: (self oopAt: olds i: i)) not ifTrue: [allYoung := 0]. ((self oopAt: olds i: i) < (Lisp at: ''perm-hi'') and: [(self oopAt: olds i: i) >= (Lisp at: ''sth-base'')]) ifTrue: [inPerm := 1]. (self isHashCopyable: (self oopAt: news i: i)) ifTrue: [Memory at: (self oopAt: news i: i) + 8 put: (Memory at: (self oopAt: olds i: i) + 8)]. Lisp call: ''mark-replaced!'' with: (self oopAt: olds i: i) with: (self oopAt: news i: i)]. i := i + 1].
    inPerm ifTrue: [Lisp call: ''perm-fix-replaced!''].
    allYoung ifTrue: [Lisp call: ''gc-minor!''] ifFalse: [lazy ifTrue: [self fwdForwardLazily] ifFalse: [Lisp call: ''gc-full!'']].
    ^Lisp call: ''mc-flush!''
  ]
  SysRtReflect class >> fwdForwardLazily [
    <lisp: ''fwd-forward-lazily!''>
    Lisp call: ''ctx-old-remember!''.
    Lisp at: ''fwd-live'' put: 1.
    Lisp call: ''mc-flush!''.
    Lisp at: ''fwd-count'' put: (Lisp at: ''fwd-count'') + 1.
    Lisp at: ''mn-fix'' put: 1.
    Lisp call: ''gc-minor!''.
    Lisp at: ''mn-fix'' put: 0
  ]
  SysRtReflect class >> isFwdClassOk: c pc: pc sc: sc [
    <lisp: ''fwd-class-ok?''>
    <arg: #sc type: ''Oop''>
    <arg: #pc type: ''Oop''>
    <arg: #c type: ''Oop''>
    ^(c = (Lisp at: ''cls-context'') or: [(c = (Lisp at: ''cls-method'')) or: [(c = (Lisp at: ''cls-block'')) or: [(c = (Lisp at: ''cls-symbol'')) or: [(c = (Lisp at: ''cls-assoc'')) or: [(c = (Lisp at: ''cls-character'')) or: [(c = pc) or: [c = sc]]]]]]]) not
  ]
  SysRtReflect class >> isBecomeSwappable: o [
    <lisp: ''become-swappable?''>
    <arg: #o type: ''Oop''>
    ^(self isPtr: o) and: [(o ~= (Lisp at: ''st-nil'')) and: [(o ~= (Lisp at: ''st-true'')) and: [(o ~= (Lisp at: ''st-false'')) and: [((Lisp call: ''class-obj?'' with: o) not) and: [((self isFwdReplaced: o) not) and: [((Lisp call: ''frozen?'' with: o) not) and: [self isFwdClassOk: ((Memory at: o) as: ''Oop'') pc: (Lisp at: ''bec-proc'') sc: (Lisp at: ''bec-sem'')]]]]]]]
  ]
  SysRtReflect class >> isBecomeSameShape: a b: b [
    <lisp: ''become-same-shape?''>
    <arg: #b type: ''Oop''>
    <arg: #a type: ''Oop''>
    ^(self oopFmt: a) = (self oopFmt: b) and: [(self oopSize: a) = (self oopSize: b)]
  ]
  SysRtReflect class >> becomeSwap: a b: b [
    <lisp: ''become-swap!''>
    <arg: #b type: ''Oop''>
    <arg: #a type: ''Oop''>
    | ca n i pa pb v |
    Lisp call: ''barrier!'' with: a.
    Lisp call: ''barrier!'' with: b.
    ca := Memory at: a.
    n := Lisp call: ''data-words'' with: (self oopFmt: a) with: (self oopSize: a).
    i := 0.
    Memory at: a put: (Memory at: b).
    Memory at: b put: ca.
    [i < n] whileTrue: [pa := (a + 24) + (8 * i). pb := (b + 24) + (8 * i). v := Memory at: pa. Memory at: pa put: (Memory at: pb). Memory at: pb put: v. i := i + 1].
    (self oopFmt: a) = self fmtPtr ifTrue: [self becomeNoteOld: a. self becomeNoteOld: b].
    (Lisp at: ''gc-marking'') ifTrue: [Lisp call: ''gc-shade!'' with: (Memory at: a). ^Lisp call: ''gc-shade!'' with: (Memory at: b)].
    ^0
  ]
  SysRtReflect class >> becomeNoteOld: o [
    <lisp: ''become-note-old!''>
    <arg: #o type: ''Oop''>
    (o >= (Lisp at: ''sth-base'') and: [o < (Lisp at: ''sth-end'')]) ifTrue: [(Lisp call: ''ct-big?'' with: o) ifTrue: [Lisp call: ''remember!'' with: o] ifFalse: [(Lisp call: ''gc-has-young?'' with: o) ifTrue: [Lisp call: ''rs-add!'' with: o]]. ^Lisp call: ''gc-regray!'' with: o].
    ^0
  ]
  SysRtReflect class >> becomeCheck: as bs: bs [
    <lisp: ''become-check''>
    <arg: #bs type: ''Oop''>
    <arg: #as type: ''Oop''>
    | i n k ok a b j a2 b2 |
    Lisp call: ''by-settle!''.
    Lisp at: ''bec-proc'' put: (Lisp call: ''find-class'' with: ''Process'').
    Lisp at: ''bec-sem'' put: (Lisp call: ''find-class'' with: ''Semaphore'').
    i := 0.
    n := self oopSize: as.
    k := 0.
    ok := 1.
    [ok and: [i < n]] whileTrue: [a := self oopAt: as i: i. b := self oopAt: bs i: i. ((self isBecomeSwappable: a) and: [(self isBecomeSwappable: b) and: [(a ~= b) and: [(((Memory at: a + 16) bitAnd: self metaEscaped) not) and: [((Memory at: b + 16) bitAnd: self metaEscaped) not]]]]) ifTrue: [Memory at: a + 16 put: ((Memory at: a + 16) bitOr: self metaEscaped). Memory at: b + 16 put: ((Memory at: b + 16) bitOr: self metaEscaped). (self isBecomeSameShape: a b: b) not ifTrue: [k := k + 1]] ifFalse: [ok := 0]. i := i + 1].
    j := 0.
    [j < i] whileTrue: [a2 := self oopAt: as i: j. b2 := self oopAt: bs i: j. (self isPtr: a2) ifTrue: [Memory at: a2 + 16 put: ((Memory at: a2 + 16) bitAnd: (-1 bitXor: self metaEscaped))]. (self isPtr: b2) ifTrue: [Memory at: b2 + 16 put: ((Memory at: b2 + 16) bitAnd: (-1 bitXor: self metaEscaped))]. j := j + 1].
    ok ifTrue: [^k].
    ^-1
  ]
  SysRtReflect class >> becomeBoth: argc k: k [
    <lisp: ''become-both!''>
    <var: #olds type: ''Oop''>
    <var: #news type: ''Oop''>
    | need i as bs a b as2 bs2 olds news j a2 b2 a3 b3 |
    need := 0.
    i := 0.
    k > 0 ifTrue: [as := self arg: argc i: 0. bs := self arg: argc i: 1. [i < (self oopSize: as)] whileTrue: [a := self oopAt: as i: i. b := self oopAt: bs i: i. (self isBecomeSameShape: a b: b) not ifTrue: [need := (need + 48) + (8 * ((Lisp call: ''data-words'' with: (self oopFmt: a) with: (self oopSize: a)) + (Lisp call: ''data-words'' with: (self oopFmt: b) with: (self oopSize: b))))]. i := i + 1]. Lisp call: ''gc-ensure!'' with: need + (2 * (24 + (16 * k)))].
    as2 := self arg: argc i: 0.
    bs2 := self arg: argc i: 1.
    olds := k > 0 ifTrue: [(Lisp call: ''array-new'' with: 2 * k) as: ''Oop''] ifFalse: [0 as: ''Oop''].
    news := (0) as: ''Oop''.
    j := 0.
    k > 0 ifTrue: [news := Lisp call: ''array-new'' with: 2 * k].
    i := 0.
    [i < (self oopSize: as2)] whileTrue: [a2 := self oopAt: as2 i: i. b2 := self oopAt: bs2 i: i. (self isBecomeSameShape: a2 b: b2) ifTrue: [self becomeSwap: a2 b: b2] ifFalse: [self ctxAtPut: olds i: j v: a2. self ctxAtPut: news i: j v: (Lisp call: ''become-copy'' with: b2). self ctxAtPut: olds i: j + 1 v: a2. j := j + 2]. i := i + 1].
    i := 0.
    j := 0.
    [i < (self oopSize: as2)] whileTrue: [a3 := self oopAt: as2 i: i. b3 := self oopAt: bs2 i: i. (self isBecomeSameShape: a3 b: b3) not ifTrue: [self ctxAtPut: olds i: j + 1 v: b3. self ctxAtPut: news i: j + 1 v: (Lisp call: ''become-copy'' with: a3). j := j + 2]. i := i + 1].
    k > 0 ifTrue: [self becomeForward: olds news: news].
    ^Lisp call: ''mc-flush!''
  ]
  SysRtReflect class >> isFwdLazyOk: olds news: news [
    <lisp: ''fwd-lazy-ok?''>
    <arg: #olds type: ''Oop''>
    <arg: #news type: ''Oop''>
    <var: #c type: ''Oop''>
    | i ok pc sc o n c |
    i := 0.
    ok := 1.
    pc := Lisp call: ''find-class'' with: ''Process''.
    sc := Lisp call: ''find-class'' with: ''Semaphore''.
    [ok and: [i < (self oopSize: olds)]] whileTrue: [o := self oopAt: olds i: i. n := self oopAt: news i: i. c := (Memory at: o) as: ''Oop''. ((self isFwdClassOk: c pc: pc sc: sc) not or: [(Lisp call: ''class-obj?'' with: o) or: [(self isImm: n) or: [(n = (Lisp at: ''st-nil'')) or: [(n = (Lisp at: ''st-true'')) or: [(n = (Lisp at: ''st-false'')) or: [(Lisp call: ''class-obj?'' with: n) or: [(self oopClass: n) = (Lisp at: ''cls-character'')]]]]]]]) ifTrue: [ok := 0]. i := i + 1].
    ^ok
  ]
  SysRtReflect class >> isRunnableDoit: m rcv: rcv [
    <lisp: ''runnable-doit?''>
    <arg: #rcv type: ''Oop''>
    <arg: #m type: ''Oop''>
    | owner |
    owner := self methOwner: m.
    ^(Lisp call: ''class-obj?'' with: owner) and: [(Lisp call: ''vf-inherits?'' with: (self valueClass: rcv) with: owner) and: [Lisp call: ''method-verify-top!'' with: m with: owner]]
  ]
  SysRtReflect class >> isReplaceable: o [
    <lisp: ''replaceable?''>
    <arg: #o type: ''Oop''>
    ^(self isPtr: o) and: [(o ~= (Lisp at: ''st-nil'')) and: [(o ~= (Lisp at: ''st-true'')) and: [(o ~= (Lisp at: ''st-false'')) and: [((Lisp call: ''class-obj?'' with: o) not) and: [(Lisp call: ''frozen?'' with: o) not]]]]]
  ]
  SysRtReflect class >> isViewArray: v [
    <lisp: ''view-array?''>
    <arg: #v type: ''Oop''>
    | ok i a |
    ^(self isPtr: v) and: [((self oopClass: v) = (Lisp at: ''cls-array'')) and: [ok := 1. i := 0. [ok and: [i < (self oopSize: v)]] whileTrue: [a := self oopAt: v i: i. ((self isInt: a) or: [((self oopClass: a) ~= (Lisp at: ''cls-assoc'')) or: [(self isInt: (self oopAt: a i: 0)) or: [(self oopClass: (self oopAt: a i: 0)) ~= (Lisp at: ''cls-symbol'')]]]) ifTrue: [ok := 0]. i := i + 1]. ok]]
  ]
  SysRtReflect class >> isScopeNamesOk: a n: n [
    <lisp: ''scope-names-ok?''>
    <arg: #a type: ''Oop''>
    | ok i |
    ^a ~= (Lisp at: ''st-nil'') and: [(Lisp call: ''ptr-array?'' with: a) and: [((self oopClass: a) = (Lisp at: ''cls-array'')) and: [((self oopSize: a) = n) and: [ok := 1. i := 0. [ok and: [i < n]] whileTrue: [((self oopAt: a i: i) = (Lisp at: ''st-nil'') or: [Lisp call: ''bytes-obj?'' with: (self oopAt: a i: i)]) not ifTrue: [ok := 0]. i := i + 1]. ok]]]]
  ]
  SysRtReflect class >> isScopeRefsOk: r [
    <lisp: ''scope-refs-ok?''>
    <arg: #r type: ''Oop''>
    | ok i |
    ^r = (Lisp at: ''st-nil'') or: [(Lisp call: ''ptr-array?'' with: r) and: [((self oopClass: r) = (Lisp at: ''cls-array'')) and: [(((self oopSize: r) rem: 2) = 0) and: [(self isScopeNamesOk: r n: (self oopSize: r)) and: [ok := 1. i := 0. [ok and: [i < (self oopSize: r)]] whileTrue: [((Lisp call: ''bytes-obj?'' with: (self oopAt: r i: i)) and: [(self oopSize: (self oopAt: r i: i)) > 0]) not ifTrue: [ok := 0]. i := i + 2]. ok]]]]]
  ]
  SysRtReflect class >> isScopeOk: c sc: sc [
    <lisp: ''scope-ok?''>
    <arg: #sc type: ''Oop''>
    <arg: #c type: ''Oop''>
    "réécrite à la main : le let du Lisp est au milieu d''un and (pas de forme du traducteur pour lui)"
    | f iv |
    (sc = (Lisp at: ''st-nil'') or: [(Lisp call: ''ptr-array?'' with: sc) not or: [(self oopClass: sc) ~= (Lisp at: ''cls-array'') or: [(self oopSize: sc) ~= 4]]]) ifTrue: [^0].
    f := self oopAt: sc i: 0.
    iv := (self oopClass: c) = (Lisp at: ''cls-metaclass'') ifTrue: [(Lisp at: ''st-nil'')] ifFalse: [self oopAt: c i: self clsIvars].
    (f = (Lisp at: ''st-nil'') or: [(self oopClass: c) ~= (Lisp at: ''cls-metaclass'') and: [self isScopeNamesOk: f n: (iv = (Lisp at: ''st-nil'') ifTrue: [0] ifFalse: [self oopSize: iv])]]) ifFalse: [^0].
    ^(self isScopeRefsOk: (self oopAt: sc i: 1)) and: [((self oopAt: sc i: 2) = (Lisp at: ''st-nil'') or: [(self isPtr: (self oopAt: sc i: 2)) and: [(self oopClass: (self oopAt: sc i: 2)) = (Lisp at: ''cls-symbol'')]]) and: [(self oopAt: sc i: 3) = (Lisp at: ''st-nil'') or: [((self oopAt: sc i: 3) = (Lisp at: ''st-true'')) or: [(self oopAt: sc i: 3) = (Lisp at: ''st-false'')]]]]
  ]
  SysRtReflect class >> isPrimCompiles: n [
    <lisp: ''prim-compiles?''>
    n caseOf: {[#(140 143 181 182 183 200 232 236 239)] -> [^1]} otherwise: [^0]
  ]
  SysRtReflect class >> isHeapWalkDead: o [
    <lisp: ''heap-walk-dead?''>
    ^(Lisp at: ''gc-phase'') = 2 and: [(o >= (Lisp at: ''sw-pos'') and: [((Memory at: o + 16) bitAnd: self metaMark) not]) or: [(Lisp at: ''sw-run'') and: [(o >= (Lisp at: ''sw-run'')) and: [o < (Lisp at: ''sw-pos'')]]]]
  ]
  SysRtReflect class >> isHeapWalkSkip: o [
    <lisp: ''heap-walk-skip?''>
    ^((Memory at: o + 16) bitAnd: self metaReplaced) or: [(Lisp call: ''gc-ctx?'' with: o) or: [self isHeapWalkDead: o]]
  ]
  SysRtReflect class >> heapWalkStep: w f: f lim: lim [
    <lisp: ''heap-walk-step!''>
    <arg: #w type: ''Oop''>
    <arg: #f type: ''Oop''>
    | pos o k found |
    pos := self oopAt: w i: 0.
    o := 0.
    k := 0.
    found := 0.
    (self oopAt: w i: 1) = (Lisp at: ''st-nil'') ifTrue: [self ctxAtPut: w i: 1 v: (self stInt: (Lisp at: ''gc-compactions'')). o := Lisp call: ''old-skip'' with: (Lisp at: ''sth-base'')] ifFalse: [((self isPtr: pos) not or: [(pos < (Lisp at: ''sth-base'')) or: [pos >= (Lisp at: ''sth-end'')]]) ifTrue: [o := -1] ifFalse: [(self oopAt: w i: 1) ~= (self stInt: (Lisp at: ''gc-compactions'')) ifTrue: [o := -1] ifFalse: [o := Lisp call: ''old-skip'' with: (Lisp call: ''heap-next'' with: pos)]]].
    o < 0 ifTrue: [^-1].
    [o and: [found = 0]] whileTrue: [((self isHeapWalkSkip: o) not and: [f = (Lisp at: ''st-nil'') or: [(Memory at: o) = f]]) ifTrue: [found := 1] ifFalse: [(k >= lim and: [(self isHeapWalkDead: o) not]) ifTrue: [found := 2] ifFalse: [k := k + 1. o := Lisp call: ''old-skip'' with: (Lisp call: ''heap-next'' with: o)]]].
    o = 0 ifTrue: [self ctxAtPut: w i: 2 v: (Lisp at: ''st-true''). ^0].
    Lisp call: ''oop-at-put!'' with: w with: 0 with: o.
    found = 1 ifTrue: [(Lisp at: ''gc-marking'') ifTrue: [Lisp call: ''gc-shade!'' with: o]. ^1].
    ^0
  ]
  SysRtReflect class >> runPrim4: n argc: argc [
    <lisp: ''run-prim4!''>
    | r v |
    (self isPrimCompiles: n) ifTrue: [r := SysRtBase regionEnter. v := 0. v := Lisp call: ''run-prim4-in!'' with: n with: argc. SysRtBase regionLeave: r. ^v].
    ^Lisp call: ''run-prim4-in!'' with: n with: argc
  ]
  SysRtReflect class >> dirtyClear [
    <lisp: ''dirty-clear!''>
    | i |
    i := 0.
    [i < (Lisp at: ''st-dirty-count'')] whileTrue: [Lisp call: ''oop-at-put!'' with: (Lisp at: ''st-dirty'') with: i with: (Lisp at: ''st-nil''). i := i + 1].
    Lisp at: ''st-dirty-count'' put: 0
  ]
  SysRtReflect class >> hexDigit: c [
    <lisp: ''hex-digit''>
    (c >= 48 and: [c <= 57]) ifTrue: [^c - 48].
    (c >= 97 and: [c <= 102]) ifTrue: [^c - 87].
    (c >= 65 and: [c <= 70]) ifTrue: [^c - 55].
    ^-1
  ]
  SysRtReflect class >> isDbFillArgsOk: argc [
    <lisp: ''db-fill-args-ok?''>
    | obj s pos k sl f |
    obj := self arg: argc i: 1.
    s := self arg: argc i: 2.
    pos := self arg: argc i: 3.
    k := self arg: argc i: 4.
    sl := self arg: argc i: 5.
    f := self arg: argc i: 6.
    ^(self isPtr: obj) and: [(Lisp call: ''bytes-obj?'' with: s) and: [(self isInt: pos) and: [(self isInt: k) and: [(Lisp call: ''ptr-array?'' with: sl) and: [(self isInt: f) and: [((self oopFmt: obj) = (self intVal: f)) and: [((self intVal: pos) >= 1) and: [((Lisp call: ''db-indexed-size'' with: obj) = (self intVal: k)) and: [self isDbSlotsOk: sl obj: obj]]]]]]]]]
  ]
  SysRtReflect class >> isDbSlotsOk: sl obj: obj [
    <lisp: ''db-slots-ok?''>
    <arg: #sl type: ''Oop''>
    <arg: #obj type: ''Oop''>
    | i ok nf v |
    i := 0.
    ok := 1.
    nf := Lisp call: ''fixed-of'' with: obj.
    [ok and: [i < (self oopSize: sl)]] whileTrue: [v := self oopAt: sl i: i. ((self isInt: v) and: [((self intVal: v) >= 0) and: [(self intVal: v) <= nf]]) not ifTrue: [ok := 0]. i := i + 1].
    ^ok
  ]
  SysRtReflect class >> isTokHasText [
    <lisp: ''tok-has-text?''>
    ^(Lisp at: ''tok-kind'') = (Lisp at: ''t-ident'') or: [((Lisp at: ''tok-kind'') = (Lisp at: ''t-keyword'')) or: [((Lisp at: ''tok-kind'') = (Lisp at: ''t-binary'')) or: [((Lisp at: ''tok-kind'') = (Lisp at: ''t-symbol'')) or: [((Lisp at: ''tok-kind'') = (Lisp at: ''t-string'')) or: [(Lisp at: ''tok-kind'') = (Lisp at: ''t-error'')]]]]]
  ]
  SysRtReflect class >> atomAddr: rcv i: i indexed: indexed [
    <lisp: ''atom-addr''>
    <arg: #rcv type: ''Oop''>
    <arg: #i type: ''Oop''>
    "adresse de la case (un mot, pas un objet), -1 si refusée"
    | s |
    (self isImm: rcv) ifTrue: [^-1].
    indexed ifTrue: [s := Lisp call: ''indexed-slot'' with: rcv with: i. (s >= 0 and: [(self oopFmt: rcv) ~= self fmtBytes]) ifTrue: [^(rcv + (8 * (s + 3))) as: ''Word'']. ^-1].
    ((self isInt: i) and: [((self intVal: i) >= 1) and: [((self intVal: i) <= (self instSize: rcv)) and: [(Lisp call: ''runtime-field?'' with: rcv with: (self intVal: i) - 1 with: -1) not]]]) ifTrue: [^(rcv + (8 * ((self intVal: i) + 2))) as: ''Word''].
    ^-1
  ]
  SysRtReflect class >> atomRaw: v words: words [
    <lisp: ''atom-raw''>
    "mot à écrire dans la case : l''entier brut d''un objet de mots, l''objet sinon"
    <arg: #v type: ''Oop''>
    Lisp at: ''atom-ok'' put: (words not or: [self isInt: v]).
    words ifTrue: [^self intVal: v].
    ^v as: ''Word''
  ]
  SysRtReflect class >> atomPrim: argc indexed: indexed op: op [
    <lisp: ''atom-prim!''>
    <var: #old type: ''Oop''>
    | rcv a words raw old v new new2 |
    rcv := self arg: argc i: 0.
    a := (Lisp call: ''frozen?'' with: rcv) ifTrue: [-1] ifFalse: [self atomAddr: rcv i: (self arg: argc i: 1) indexed: indexed].
    words := indexed and: [(self isPtr: rcv) and: [(self oopFmt: rcv) = self fmtWords]].
    a < 0 ifTrue: [^0].
    raw := Memory at: a.
    (words and: [(Lisp call: ''fits-int?'' with: raw) not]) ifTrue: [^0].
    old := words ifTrue: [self stInt: raw] ifFalse: [raw as: ''Oop''].
    v := self arg: argc i: 2.
    op = 0 ifTrue: [new := self atomRaw: (self arg: argc i: 3) words: words. (Lisp at: ''atom-ok'') not ifTrue: [^0]. old ~= v ifTrue: [^self primReturn: argc v: (Lisp at: ''st-false'')]. Lisp call: ''barrier!'' with: rcv. ^self primReturn: argc v: ((Memory at: a compareAndSwap: raw with: new) ifTrue: [(Lisp at: ''st-true'')] ifFalse: [(Lisp at: ''st-false'')])].
    op = 1 ifTrue: [new2 := self atomRaw: v words: words. (Lisp at: ''atom-ok'') ifTrue: [Lisp call: ''barrier!'' with: rcv. Memory at: a atomicSwap: new2. ^self primReturn: argc v: old]. ^0].
    ((self isInt: old) and: [(self isInt: v) and: [Lisp call: ''fits-int?'' with: (self intVal: old) + (self intVal: v)]]) ifTrue: [Lisp call: ''barrier!'' with: rcv. Memory at: a atomicAdd: (words ifTrue: [self intVal: v] ifFalse: [2 * (self intVal: v)]). ^self primReturn: argc v: old].
    ^0
  ]
  SysRtReflect class >> intString: v b: b [
    <lisp: ''int-string''>
    <returns: ''Oop''>
    | i neg len m d r |
    (Lisp at: ''int-digits'') = 0 ifTrue: [Lisp at: ''int-digits'' put: (SysRtBase xmalloc: 80)].
    i := 79.
    neg := v < 0.
    len := 0.
    v = 0 ifTrue: [Memory u8At: (Lisp at: ''int-digits'') + i put: 48. i := i - 1] ifFalse: [m := neg ifTrue: [v] ifFalse: [0 - v]. [m ~= 0] whileTrue: [d := 0 - (m - ((m quo: b) * b)). Memory u8At: (Lisp at: ''int-digits'') + i put: (d < 10 ifTrue: [48 + d] ifFalse: [55 + d]). i := i - 1. m := m quo: b]].
    neg ifTrue: [Memory u8At: (Lisp at: ''int-digits'') + i put: 45. i := i - 1].
    len := 79 - i.
    r := Lisp call: ''oop-alloc'' with: (Lisp at: ''cls-string'') with: self fmtBytes with: len.
    SysRtBase memcpy: r + 24 src: (Lisp at: ''int-digits'') + (i + 1) n: len.
    ^r
  ]
  SysRtReflect class >> isDbKeyOk: k [
    <lisp: ''db-key-ok?''>
    <arg: #k type: ''Oop''>
    ^(self isInt: k) or: [((self oopClass: k) = (Lisp at: ''cls-string'')) or: [(self oopClass: k) = (Lisp at: ''cls-symbol'')]]
  ]
  SysRtReflect class >> isDbSameKind: a b: b [
    <lisp: ''db-same-kind?''>
    <arg: #b type: ''Oop''>
    <arg: #a type: ''Oop''>
    (self isInt: a) ifTrue: [^self isInt: b].
    ^(self isPtr: b) and: [self isDbKeyOk: a]
  ]
  SysRtReflect class >> dbKeyCmp: a b: b [
    <lisp: ''db-key-cmp''>
    <arg: #b type: ''Oop''>
    <arg: #a type: ''Oop''>
    | n1 n2 r |
    (self isInt: a) ifTrue: [a < b ifTrue: [^-1]. a > b ifTrue: [^1]. ^0].
    n1 := self oopSize: a.
    n2 := self oopSize: b.
    r := Memory compare: a + 24 with: b + 24 count: (self min: n1 b: n2).
    r < 0 ifTrue: [^-1].
    r > 0 ifTrue: [^1].
    n1 < n2 ifTrue: [^-1].
    n1 > n2 ifTrue: [^1].
    ^0
  ]
  SysRtReflect class >> isImm: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^o bitAnd: 3
  ]
  SysRtReflect class >> oopFmt: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(Memory at: o + 16) bitAnd: 3
  ]
  SysRtReflect class >> oopAt: o i: i [
    <inline>
    <arg: #o type: ''Oop''>
    <returns: ''Oop''>
    ^(Memory at: o + ((i + 3) * 8)) as: ''Oop''
  ]
  SysRtReflect class >> stBool: b [
    <inline>
    <returns: ''Oop''>
    ^b ifTrue: [Lisp at: ''st-true''] ifFalse: [Lisp at: ''st-false'']
  ]
  SysRtReflect class >> isPtr: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(o bitAnd: 3) not
  ]
  SysRtReflect class >> isInt: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^o bitAnd: 1
  ]
  SysRtReflect class >> oopByteAt: o i: i [
    <inline>
    <arg: #o type: ''Oop''>
    ^Memory u8At: (o + 24) + i
  ]
  SysRtReflect class >> ctxAtPut: o i: i v: v [
    <inline>
    <barrier>
    <arg: #o type: ''Oop''>
    <arg: #v type: ''Oop''>
    ^Memory at: o + ((i + 3) * 8) put: v
  ]
  SysRtReflect class >> max: a b: b [
    <inline>
    ^a > b ifTrue: [a] ifFalse: [b]
  ]
  SysRtReflect class >> intVal: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^o >> 1
  ]
  SysRtReflect class >> arg: argc i: i [
    <inline>
    <returns: ''Oop''>
    ^self oopAt: (Lisp at: ''ip-ctx'') i: (self argSlot: argc i: i)
  ]
  SysRtReflect class >> argSlot: argc i: i [
    <inline>
    ^(Lisp at: ''ip-sp'') - ((argc - i) + 1)
  ]
  SysRtReflect class >> push: v [
    <arg: #v type: ''Oop''>
    self ctxAtPut: (Lisp at: ''ip-ctx'') i: (Lisp at: ''ip-sp'') v: v.
    Lisp at: ''ip-sp'' put: (Lisp at: ''ip-sp'') + 1
  ]
  SysRtReflect class >> oopSize: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(Memory at: o + 16) >> 8
  ]
  SysRtReflect class >> min: a b: b [
    <inline>
    ^a < b ifTrue: [a] ifFalse: [b]
  ]
  SysRtReflect class >> isFloat: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(o bitAnd: 7) = 2
  ]
  SysRtReflect class >> oopClass: o [
    <inline>
    <arg: #o type: ''Oop''>
    <returns: ''Oop''>
    ^(o bitAnd: 3) = 0 ifTrue: [(Memory at: o) as: ''Oop''] ifFalse: [(o bitAnd: 1) = 1 ifTrue: [Lisp at: ''cls-smallint''] ifFalse: [Lisp at: ''cls-smallfloat'']]
  ]
  SysRtReflect class >> oopByteAtPut: o i: i v: v [
    <inline>
    <arg: #o type: ''Oop''>
    ^Memory u8At: (o + 24) + i put: v
  ]
  SysRtReflect class >> stInt: n [
    <inline>
    <returns: ''Oop''>
    ^((n << 1) bitOr: 1) as: ''Oop''
  ]
  SysRtReflect class >> primReturn: argc v: v [
    <inline>
    <arg: #v type: ''Oop''>
    Lisp at: ''ip-sp'' put: (Lisp at: ''ip-sp'') - (argc + 1).
    self push: v.
    ^1
  ]
  SysRtReflect class >> fmtFree [ <constant> ^3 ]
  SysRtReflect class >> clsMethods [ <constant> ^1 ]
  SysRtReflect class >> fmtPtr [ <constant> ^0 ]
  SysRtReflect class >> fmtWords [ <constant> ^2 ]
  SysRtReflect class >> clsFixed [ <constant> ^3 ]
  SysRtReflect class >> metaMark [ <constant> ^16 ]
  SysRtReflect class >> clsIvars [ <constant> ^6 ]
  SysRtReflect class >> fmtBytes [ <constant> ^1 ]
  SysRtReflect class >> metaReplaced [ <constant> ^32 ]
  SysRtReflect class >> metaEscaped [ <constant> ^128 ]
  SysRtReflect class >> clsSuper [ <constant> ^0 ]
  SysRtReflect class >> clsMcount [ <constant> ^8 ]
  SysRtReflect class >> becomeCopy: o [
    <lisp: ''become-copy''>
    <returns: ''Oop''>
    <arg: #o type: ''Oop''>
    | c |
    c := Lisp call: ''oop-alloc'' with: (self oopClass: o) with: (self oopFmt: o) with: (self oopSize: o).
    Lisp call: ''copy-elements!'' with: c with: 0 with: o with: 0 with: (self oopSize: o).
    ^c
  ]
  SysRtReflect class >> activateFromArray: m [
    <lisp: ''activate-from-array!''>
    <var: #c type: ''Oop''>
    <arg: #m type: ''Oop''>
    | j na nt n c caNext j2 |
    (Lisp call: ''prof-counting?'') ifTrue: [Lisp call: ''prof-call!'' with: m].
    Lisp at: ''ip-sp'' put: (Lisp at: ''ip-sp'') - 2.
    Lisp call: ''ctx-save!''.
    j := self oopAt: m i: self mJit.
    ((j bitAnd: 1) and: [j > 3]) ifTrue: [self ctxAtPut: m i: self mJit v: j - 2] ifFalse: [j > -1 ifTrue: [Lisp call: ''stjit-count!'' with: m with: j] ifFalse: [(Lisp at: ''opt-threshold'') ifTrue: [Lisp call: ''opt-sample!'' with: m with: j]]].
    na := self methNargs: m.
    nt := (self methNargs: m) + (self methNtemps: m).
    n := (self cFixed + nt) + (self methStack: m).
    c := (0) as: ''Oop''.
    n < (Lisp at: ''ctx-free-max'') ifTrue: [c := (Memory at: (Lisp at: ''ctx-free'') + (n * 8)) as: ''Oop''].
    c ifTrue: [caNext := self oopAt: c i: self cSender. Memory at: (Lisp at: ''ctx-free'') + (n * 8) put: (caNext = (Lisp at: ''st-nil'') ifTrue: [0] ifFalse: [caNext]). Memory at: c + 16 put: n << 8. Memory fill: c + (8 * (3 + self cFixed)) words: n - self cFixed with: (Lisp at: ''st-nil'')] ifFalse: [c := Lisp call: ''oop-alloc'' with: (Lisp at: ''cls-context'') with: self fmtPtr with: n].
    self ctxAtPut: c i: self cSender v: (Lisp at: ''ip-ctx'').
    self ctxAtPut: c i: self cPc v: (self stInt: 0).
    self ctxAtPut: c i: self cSp v: (self stInt: self cFixed + nt).
    self ctxAtPut: c i: self cMethod v: m.
    self ctxAtPut: c i: self cRcv v: (self oopAt: (Lisp at: ''ip-ctx'') i: (Lisp at: ''ip-sp'')).
    self ctxAtPut: c i: self cOuter v: (Lisp at: ''st-nil'').
    na ifTrue: [Memory copyTo: c + (8 * (3 + self cFixed)) from: (self oopAt: (Lisp at: ''ip-ctx'') i: (Lisp at: ''ip-sp'') + 1) + 24 count: 8 * na].
    Lisp at: ''ip-ctx'' put: c.
    Lisp at: ''ip-pc'' put: 0.
    Lisp at: ''ip-sp'' put: self cFixed + nt.
    c < (Lisp at: ''nur-lo'') ifTrue: [^Lisp call: ''ctx-cache!''].
    Lisp at: ''ip-code'' put: (self oopAt: m i: self mCode) + 24.
    Lisp at: ''ip-lits'' put: (self oopAt: m i: self mLits).
    j2 := self oopAt: m i: self mJit.
    j2 < -1 ifTrue: [Lisp call: ''stjit-enter!'' with: m] ifFalse: [j2 = -1 ifTrue: [Lisp call: ''opt-dead-enter!'' with: m]].
    ((Lisp call: ''stepping?'') and: [(Lisp at: ''ip-proc'') = (Lisp at: ''step-proc'')]) ifTrue: [Lisp at: ''ip-code'' put: (Lisp at: ''step-trap''). ^0].
    ^0
  ]
  SysRtReflect class >> globalClassOf: name [
    <lisp: ''global-class-of''>
    <returns: ''Oop''>
    | a |
    a := Lisp call: ''global-find'' with: name.
    (a and: [Lisp call: ''class-obj?'' with: (self oopAt: a i: 1)]) ifTrue: [^self oopAt: a i: 1].
    ^(0) as: ''Oop''
  ]
  "le compilateur Smalltalk sert-il ici ? (prim 241 en lecture, Compiler usesSmalltalk : le repli des
   primitives du compilateur écrit en Lisp, qui échouent toujours) : oui une fois chargé en entier
   (StScanner, de 84-stscanner.st, le dernier de ses fichiers), même quand le noyau se charge encore
   par ses sources (st-compiler à 0 : les fichiers passent par le chargeur du runtime jusqu''à la fin ;
   StLoader se sert de méthodes des fichiers suivants) ; liaison créée à nil par une référence en
   avant avant la classe : seulement sa valeur compte"
  SysRtReflect class >> smalltalkCompilerReady [
    <noinline>
    | g |
    (Lisp at: ''st-compiler'') = 1 ifTrue: [^true].
    g := Lisp call: ''global-find'' with: ''StScanner''.
    ^g ~= 0 and: [(Lisp call: ''oop-at'' with: g with: 1) ~= (Lisp at: ''st-nil'')]
  ]
  SysRtReflect class >> runPrim4In: n argc: argc [
    <lisp: ''run-prim4-in!''>
    | rcv e r m sub from size m2 i found k old a i2 k2 cells a2 old2 i3 on old3 k3 r2 i4 ok h l obj sl f c a3 r3 i5 marker v j k4 fixed v2 obj2 id sl2 f2 oids len r4 s pos nf k5 f3 a4 i6 tbl m3 i7 j2 k6 stop mask tb src b i8 j3 k7 stop2 c2 src2 r5 i9 j4 r6 c3 name a5 p r7 i10 ns b2 site k8 cs j5 k9 n2 a6 str o m4 sel ok2 b3 old4 idx r8 epoch s2 b4 len2 base i11 neg v3 ok3 big d r9 b5 key cnt inner lo hi ok4 mid k10 sub2 m5 na nt i12 m6 m7 node r10 m8 items r11 i13 it p2 m9 r12 src3 iv cv gl m10 r13 m11 a7 i14 ok5 x r14 a8 i15 ok6 a9 k11 w f4 lim r15 k12 i16 r16 j6 items2 i17 bad r17 i18 o2 i19 k13 i20 arr j7 v4 v5 need i21 x2 arr2 o3 n1 n22 r18 |
    rcv := self arg: argc i: 0.
    n caseOf: {[#(361 362 363)] -> [^Lisp call: ''proxy-prim!'' with: n with: argc]. [140] -> [^0]. [178] -> [sub := self arg: argc i: 1. from := self arg: argc i: 2. ((Lisp call: ''bytes-obj?'' with: rcv) and: [(Lisp call: ''bytes-obj?'' with: sub) and: [(self isInt: from) and: [(self oopSize: sub) > 0]]]) ifTrue: [size := self oopSize: rcv. m2 := self oopSize: sub. i := self max: 0 b: (self intVal: from) - 1. found := 0. (i + m2) <= size ifTrue: [k := Memory in: (rcv + 24) + i count: size - i find: sub + 24 count: m2. k >= 0 ifTrue: [found := (i + k) + 1]]. ^self primReturn: argc v: (self stInt: found)]. ^0]. [213] -> [((self isImm: rcv) or: [((self arg: argc i: 1) = (Lisp at: ''st-true'') or: [(self arg: argc i: 1) = (Lisp at: ''st-false'')]) not]) ifTrue: [^0]. old := (Memory at: rcv + 16) bitAnd: self metaWatched. Memory at: rcv + 16 put: ((self arg: argc i: 1) = (Lisp at: ''st-true'') ifTrue: [(Memory at: rcv + 16) bitOr: self metaWatched] ifFalse: [(Memory at: rcv + 16) bitAnd: (-1 - self metaWatched)]). ^self primReturn: argc v: (self stBool: old)]. [214] -> [^self primReturn: argc v: (self stBool: ((self isPtr: rcv) and: [(Memory at: rcv + 16) bitAnd: self metaWatched]))]. [215] -> [Lisp call: ''gc-ensure!'' with: 64 + (8 * (Lisp at: ''st-dirty-count'')). (Lisp at: ''st-dirty-overflow'') ifTrue: [self dirtyClear. Lisp at: ''st-dirty-overflow'' put: 0. ^self primReturn: argc v: (self stInt: -1)]. a := Lisp call: ''oop-alloc'' with: (Lisp at: ''cls-array'') with: self fmtPtr with: (Lisp at: ''st-dirty-count''). i2 := 0. [i2 < (Lisp at: ''st-dirty-count'')] whileTrue: [self oopAtPut: a i: i2 v: (self oopAt: (Lisp at: ''st-dirty'') i: i2). i2 := i2 + 1]. self dirtyClear. ^self primReturn: argc v: a]. [216] -> [k2 := self arg: argc i: 1. ((self isInt: k2) and: [(self intVal: k2) = -1]) ifTrue: [^self primReturn: argc v: (self stInt: ((Lisp at: ''st-dirty'') ifTrue: [(self oopSize: (Lisp at: ''st-dirty'')) quo: 2] ifFalse: [0]))]. ((self isInt: k2) and: [((self intVal: k2) >= 0) and: [(self intVal: k2) <= 8388608]]) ifTrue: [cells := 2 * (self intVal: k2). Lisp call: ''gc-ensure!'' with: 64 + (8 * cells). a2 := Lisp call: ''oop-alloc'' with: (Lisp at: ''cls-array'') with: self fmtPtr with: cells. old2 := (Lisp at: ''st-dirty'') ifTrue: [(self oopSize: (Lisp at: ''st-dirty'')) quo: 2] ifFalse: [0]. i3 := 0. [i3 < (Lisp at: ''st-dirty-count'') and: [i3 < cells]] whileTrue: [self oopAtPut: a2 i: i3 v: (self oopAt: (Lisp at: ''st-dirty'') i: i3). i3 := i3 + 1]. cells < (Lisp at: ''st-dirty-count'') ifTrue: [Lisp at: ''st-dirty-overflow'' put: 1]. Lisp at: ''st-dirty-count'' put: i3. Lisp at: ''st-dirty'' put: a2. ^self primReturn: argc v: (self stInt: old2)]. ^0]. [217] -> [on := self arg: argc i: 1. old3 := (Lisp at: ''st-dirty-raise''). (on = (Lisp at: ''st-true'') or: [on = (Lisp at: ''st-false'')]) ifTrue: [Lisp at: ''st-dirty-raise'' put: on = (Lisp at: ''st-true''). ^self primReturn: argc v: (self stBool: old3)]. ^0]. [218] -> [((Lisp call: ''bytes-obj?'' with: rcv) and: [((self oopSize: rcv) bitAnd: 1) = 0]) ifTrue: [k3 := (self oopSize: rcv) quo: 2. Lisp call: ''gc-ensure!'' with: 64 + k3. rcv := self arg: argc i: 0. r2 := Lisp call: ''oop-alloc'' with: (Lisp at: ''cls-string'') with: self fmtBytes with: k3. i4 := 0. ok := 1. [ok and: [i4 < k3]] whileTrue: [h := self hexDigit: (self oopByteAt: rcv i: 2 * i4). l := self hexDigit: (self oopByteAt: rcv i: 1 + (2 * i4)). (h < 0 or: [l < 0]) ifTrue: [ok := 0] ifFalse: [self oopByteAtPut: r2 i: i4 v: (16 * h) + l]. i4 := i4 + 1]. ok ifTrue: [^self primReturn: argc v: r2]. ^0]. ^0]. [219] -> [((self isDbFillArgsOk: argc) and: [((self isFrozen: (self arg: argc i: 1)) not) and: [(Lisp call: ''runtime-field?'' with: (self arg: argc i: 1) with: 0 with: -1) not]]) ifTrue: [Lisp call: ''gc-ensure!'' with: 1024 + (48 * (self oopSize: (self arg: argc i: 2))). Lisp at: ''db-base'' put: ((self arg: argc i: 2) as: ''Word'') + 24. Lisp at: ''db-pos'' put: (self intVal: (self arg: argc i: 3)) - 1. Lisp at: ''db-lim'' put: (self oopSize: (self arg: argc i: 2)). Lisp at: ''db-bad'' put: 0. (Lisp call: ''db-fill!'' with: (self arg: argc i: 1) with: (self arg: argc i: 5) with: (self intVal: (self arg: argc i: 4)) with: (self intVal: (self arg: argc i: 6)) with: (self arg: argc i: 7)) ifTrue: [^self primReturn: argc v: (Lisp call: ''db-refs-array'')]. ^0]. ^0]. [220] -> [obj := self arg: argc i: 1. sl := self arg: argc i: 2. f := self arg: argc i: 3. ((self isPtr: obj) and: [(Lisp call: ''ptr-array?'' with: sl) and: [(self isInt: f) and: [((self oopFmt: obj) = (self intVal: f)) and: [self isDbSlotsOk: sl obj: obj]]]]) ifTrue: [c := Lisp call: ''db-count-refs'' with: obj with: sl with: (self intVal: f) with: (self arg: argc i: 4). Lisp call: ''gc-ensure!'' with: 64 + (8 * c). obj := self arg: argc i: 1. sl := self arg: argc i: 2. f := self arg: argc i: 3. a3 := Lisp call: ''oop-alloc'' with: (Lisp at: ''cls-array'') with: self fmtPtr with: c. r3 := 0. i5 := 0. marker := self arg: argc i: 4. [i5 < (self oopSize: sl)] whileTrue: [v := Lisp call: ''db-field'' with: obj with: sl with: i5. (Lisp call: ''db-immediate?'' with: v with: marker) not ifTrue: [self oopAtPut: a3 i: r3 v: v. r3 := r3 + 1]. i5 := i5 + 1]. (self intVal: f) = self fmtPtr ifTrue: [j := 0. k4 := Lisp call: ''db-indexed-size'' with: obj. fixed := Lisp call: ''fixed-of'' with: obj. [j < k4] whileTrue: [v2 := self oopAt: obj i: fixed + j. (Lisp call: ''db-immediate?'' with: v2 with: marker) not ifTrue: [self oopAtPut: a3 i: r3 v: v2. r3 := r3 + 1]. j := j + 1]]. ^self primReturn: argc v: a3]. ^0]. [221] -> [obj2 := self arg: argc i: 1. id := self arg: argc i: 2. sl2 := self arg: argc i: 3. f2 := self arg: argc i: 4. oids := self arg: argc i: 5. ((self isPtr: obj2) and: [(self isInt: id) and: [(Lisp call: ''ptr-array?'' with: sl2) and: [(self isInt: f2) and: [(Lisp call: ''ptr-array?'' with: oids) and: [((self oopFmt: obj2) = (self intVal: f2)) and: [(self isDbSlotsOk: sl2 obj: obj2) and: [Lisp call: ''db-encode!'' with: obj2 with: (self intVal: id) with: sl2 with: (self intVal: f2) with: oids with: (self arg: argc i: 6)]]]]]]]) ifTrue: [len := SysRtBase sbLen: (Lisp at: ''db-out''). Lisp call: ''gc-ensure!'' with: 64 + len. r4 := Lisp call: ''oop-alloc'' with: (Lisp at: ''cls-string'') with: self fmtBytes with: len. SysRtBase memcpy: r4 + 24 src: (SysRtBase sbStr: (Lisp at: ''db-out'')) n: len. ^self primReturn: argc v: r4]. ^0]. [222] -> [s := self arg: argc i: 1. pos := self arg: argc i: 2. nf := self arg: argc i: 3. k5 := self arg: argc i: 4. f3 := self arg: argc i: 5. ((Lisp call: ''bytes-obj?'' with: s) and: [(self isInt: pos) and: [(self isInt: nf) and: [(self isInt: k5) and: [(self isInt: f3) and: [(self intVal: pos) >= 1]]]]]) ifTrue: [Lisp at: ''db-base'' put: (s as: ''Word'') + 24. Lisp at: ''db-pos'' put: (self intVal: pos) - 1. Lisp at: ''db-lim'' put: (self oopSize: s). Lisp at: ''db-bad'' put: 0. (Lisp call: ''db-scan-refs!'' with: (self intVal: nf) with: (self intVal: k5) with: (self intVal: f3)) ifTrue: [Lisp call: ''gc-ensure!'' with: 64 + (4 * (Lisp at: ''db-nrefs'')). a4 := Lisp call: ''oop-alloc'' with: (Lisp at: ''cls-array'') with: self fmtPtr with: ((Lisp at: ''db-nrefs'') quo: 2). i6 := 0. [i6 < ((Lisp at: ''db-nrefs'') quo: 2)] whileTrue: [self oopAtPut: a4 i: i6 v: (self stInt: (Memory at: (Lisp at: ''db-refs'') + ((1 + (2 * i6)) * 8))). i6 := i6 + 1]. ^self primReturn: argc v: a4]. ^0]. ^0]. [#(226 227 228 229 230 231)] -> [^self atomPrim: argc indexed: (n bitAnd: 1) = 1 op: ((n - 226) quo: 2)]. [233] -> [tbl := self arg: argc i: 1. m3 := self arg: argc i: 2. i7 := self arg: argc i: 3. j2 := self arg: argc i: 4. ((Lisp call: ''bytes-obj?'' with: rcv) and: [(Lisp call: ''bytes-obj?'' with: tbl) and: [((self oopSize: tbl) = 256) and: [(self isInt: m3) and: [(self isInt: i7) and: [(self isInt: j2) and: [((self intVal: i7) >= 1) and: [(self intVal: j2) <= (self oopSize: rcv)]]]]]]]) ifTrue: [k6 := (self intVal: i7) - 1. stop := self intVal: j2. mask := self intVal: m3. tb := tbl + 24. src := rcv + 24. [k6 < stop and: [(Memory u8At: tb + (Memory u8At: src + k6)) bitAnd: mask]] whileTrue: [k6 := k6 + 1]. ^self primReturn: argc v: (self stInt: k6 + 1)]. ^0]. [234] -> [b := self arg: argc i: 1. i8 := self arg: argc i: 2. j3 := self arg: argc i: 3. ((Lisp call: ''bytes-obj?'' with: rcv) and: [(self isInt: b) and: [(self isInt: i8) and: [(self isInt: j3) and: [((self intVal: i8) >= 1) and: [(self intVal: j3) <= (self oopSize: rcv)]]]]]) ifTrue: [k7 := (self intVal: i8) - 1. stop2 := self intVal: j3. c2 := self intVal: b. src2 := rcv + 24. r5 := 0. [k7 < stop2] whileTrue: [(Memory u8At: src2 + k7) = c2 ifTrue: [r5 := r5 + 1]. k7 := k7 + 1]. ^self primReturn: argc v: (self stInt: r5)]. ^0]. [235] -> [i9 := self arg: argc i: 1. j4 := self arg: argc i: 2. ((Lisp call: ''bytes-obj?'' with: rcv) and: [(self isInt: i9) and: [(self isInt: j4) and: [((self intVal: i9) >= 1) and: [((self intVal: j4) <= (self oopSize: rcv)) and: [((self intVal: i9) <= ((self intVal: j4) + 1)) and: [(Memory in: (rcv + 24) + ((self intVal: i9) - 1) count: ((self intVal: j4) - (self intVal: i9)) + 1 find: '''' count: 1) < 0]]]]]]) ifTrue: [Lisp call: ''gc-ensure!'' with: 256 + ((self intVal: j4) - (self intVal: i9)). i9 := self arg: argc i: 1. j4 := self arg: argc i: 2. r6 := self arg: argc i: 0. (Lisp at: ''tmp-sb'') = 0 ifTrue: [Lisp at: ''tmp-sb'' put: (SysRtBase sbNew)]. SysRtBase sbReset: (Lisp at: ''tmp-sb''). SysRtBase sbPutn: (Lisp at: ''tmp-sb'') p: (r6 + 24) + ((self intVal: i9) - 1) k: ((self intVal: j4) - (self intVal: i9)) + 1. ^self primReturn: argc v: (Lisp call: ''st-symbol'' with: (SysRtBase sbStr: (Lisp at: ''tmp-sb'')))]. ^0]. [237] -> [c3 := self arg: argc i: 2. ((Lisp call: ''bytes-obj?'' with: (self arg: argc i: 1)) and: [((self oopSize: (self arg: argc i: 1)) > 0) and: [(c3 = (Lisp at: ''st-true'') or: [c3 = (Lisp at: ''st-false'')]) and: [(Lisp at: ''st-in-vat'') not or: [(c3 = (Lisp at: ''st-false'')) or: [Lisp call: ''cap-granted?'' with: 3]]]]]) ifTrue: [Lisp call: ''gc-ensure!'' with: 4096 + (16 * (self oopSize: (Lisp at: ''st-globals''))). name := Lisp call: ''oop-cstr'' with: (self arg: argc i: 1). a5 := Lisp call: ''global-find'' with: name. ^self primReturn: argc v: (a5 ifTrue: [a5] ifFalse: [((self arg: argc i: 2) = (Lisp at: ''st-true'') and: [(Lisp at: ''vmw-sealed'')]) ifTrue: [^0] ifFalse: [(self arg: argc i: 2) = (Lisp at: ''st-true'') ifTrue: [Lisp call: ''global-ref'' with: name] ifFalse: [(Lisp at: ''st-nil'')]]])]. ^0]. [301] -> [(Lisp call: ''method-verify-top!'' with: rcv with: (self arg: argc i: 1)) ifTrue: [^self primReturn: argc v: (Lisp at: ''st-nil'')]. Lisp call: ''gc-ensure!'' with: 256. ^self primReturn: argc v: (Lisp call: ''st-string'' with: (Lisp at: ''vf-msg''))]. [#(303 304 305 306 307 308)] -> [^Lisp call: ''smirror-prim!'' with: n with: argc]. [#(310 311 312 313 314 317)] -> [^Lisp call: ''vsym-prim!'' with: n with: argc]. [318] -> [(Lisp call: ''proc-vat-of-active'') = (Lisp at: ''st-nil'') ifTrue: [^Lisp call: ''vat-deny-log-prim!'' with: argc]. ^0]. [#(319 342 343 344 345 346 347 348)] -> [^Lisp call: ''capa-prim!'' with: n with: argc]. [#(351 352 353 354)] -> [^Lisp call: ''port-prim!'' with: n with: argc]. [#(356 357 358 359)] -> [^Lisp call: ''opt-prim!'' with: n with: argc]. [360] -> [argc = 4 ifTrue: [^Lisp call: ''image-install-prim!'' with: argc]. ^0]. [355] -> [(Lisp call: ''stjit-profile-of'' with: rcv) = 0 ifTrue: [^self primReturn: argc v: (Lisp at: ''st-nil'')]. Lisp call: ''gc-ensure!'' with: 128 * (2 + (self intVal: (self oopAt: (Lisp call: ''stjit-profile-of'' with: rcv) i: 1))). p := Lisp call: ''stjit-profile-of'' with: (self arg: argc i: 0). r7 := 0. i10 := 0. ns := 0. ns := self intVal: (self oopAt: p i: 1). r7 := Lisp call: ''array-new'' with: ns. [i10 < ns] whileTrue: [b2 := 2 + ((Lisp at: ''stjit-prof-site'') * i10). site := Lisp call: ''array-new'' with: 3. k8 := 0. cs := 0. j5 := 0. k8 := self intVal: (self oopAt: p i: b2 + 1). cs := Lisp call: ''array-new'' with: (k8 > 4 ifTrue: [4] ifFalse: [k8]). [j5 < (self oopSize: cs)] whileTrue: [self ctxAtPut: cs i: j5 v: (self oopAt: p i: b2 + (2 + j5)). j5 := j5 + 1]. self ctxAtPut: site i: 0 v: (self oopAt: p i: b2). self ctxAtPut: site i: 1 v: cs. self ctxAtPut: site i: 2 v: (self stBool: k8 > 4). self oopAtPut: r7 i: i10 v: site. i10 := i10 + 1]. ^self primReturn: argc v: r7]. [350] -> [k9 := self arg: argc i: 1. n2 := 0. (self isInt: k9) ifTrue: [n2 := self intVal: k9] ifFalse: [(Lisp call: ''bytes-obj?'' with: k9) ifTrue: [n2 := Lisp call: ''prim-number-of'' with: (Lisp call: ''oop-cstr'' with: k9)]]. (Lisp call: ''prim-name-of'' with: n2) = 0 ifTrue: [^self primReturn: argc v: (Lisp at: ''st-nil'')]. Lisp call: ''gc-ensure!'' with: 512. a6 := Lisp call: ''array-new'' with: 4. str := Lisp call: ''st-string'' with: (Lisp call: ''prim-name-of'' with: n2). self ctxAtPut: a6 i: 0 v: (self stInt: n2). self ctxAtPut: a6 i: 1 v: str. self ctxAtPut: a6 i: 2 v: (self stInt: (Lisp call: ''prim-genre-of'' with: n2)). self ctxAtPut: a6 i: 3 v: (self stBool: (Lisp call: ''prim-fast?'' with: n2)). ^self primReturn: argc v: a6]. [302] -> [o := argc = 1 ifTrue: [self arg: argc i: 1] ifFalse: [rcv]. ^self primReturn: argc v: (self stBool: ((self isPtr: o) and: [self isFrozen: o]))]. [238] -> [m4 := self arg: argc i: 1. sel := self arg: argc i: 2. ((Lisp call: ''smirror-ok?'' with: argc with: 3 with: rcv) and: [(Lisp call: ''class-obj?'' with: rcv) and: [(self isPtr: m4) and: [((self oopClass: m4) = (Lisp at: ''cls-method'')) and: [(self isPtr: sel) and: [(self oopClass: sel) = (Lisp at: ''cls-symbol'')]]]]]) ifTrue: [Lisp call: ''gc-ensure!'' with: 1024 + (32 * ((self oopAt: rcv i: self clsMethods) = (Lisp at: ''st-nil'') ifTrue: [16] ifFalse: [self oopSize: (self oopAt: rcv i: self clsMethods)])). Lisp at: ''install-authority'' put: ((self arg: argc i: 3) = (Lisp at: ''st-smirror'') ifTrue: [1] ifFalse: [0]). ok2 := Lisp call: ''method-install!'' with: (self arg: argc i: 0) with: (self arg: argc i: 2) with: (self arg: argc i: 1). Lisp at: ''install-authority'' put: 1. ok2 ifTrue: [^self primReturn: argc v: (self arg: argc i: 1)]. ^0]. ^0]. [244] -> [^self primReturn: argc v: (self stInt: 0)]. [243] -> [^self primReturn: argc v: (self stBool: (Lisp at: ''st-quit''))]. [240] -> [((self isInt: (self arg: argc i: 1)) and: [Lisp call: ''bytes-obj?'' with: (self arg: argc i: 2)]) ifTrue: [Lisp call: ''load-error!'' with: (self intVal: (self arg: argc i: 1)) with: (Lisp call: ''oop-cstr'' with: (self arg: argc i: 2)). ^self primReturn: argc v: rcv]. ^0]. [241] -> [b3 := self arg: argc i: 1. old4 := self stBool: self smalltalkCompilerReady. ((Lisp at: ''st-in-vat'') and: [b3 ~= (Lisp at: ''st-nil'')]) ifTrue: [^0]. b3 = (Lisp at: ''st-true'') ifTrue: [Lisp at: ''st-compiler'' put: 1. ^self primReturn: argc v: old4]. b3 = (Lisp at: ''st-false'') ifTrue: [^0]. b3 = (Lisp at: ''st-nil'') ifTrue: [^self primReturn: argc v: old4]. ^0]. [242] -> [((self isPtr: rcv) and: [((self oopClass: rcv) = (Lisp at: ''cls-method'')) and: [((self methNargs: rcv) = 0) and: [self isRunnableDoit: rcv rcv: (self arg: argc i: 1)]]]) ifTrue: [Lisp call: ''gc-ensure!'' with: 1024 + (8 * ((self cFixed + (self methNtemps: rcv)) + (self methStack: rcv))). idx := 0. r8 := 0. epoch := (Lisp at: ''run-epoch''). Lisp call: ''ctx-save!''. idx := Memory at: (Lisp at: ''st-roots'') + 8. Lisp call: ''root-add!'' with: (Lisp at: ''ip-ctx''). r8 := Lisp call: ''st-run-method'' with: (self arg: argc i: 0) with: (self arg: argc i: 1). epoch = (Lisp at: ''run-epoch'') ifTrue: [Lisp call: ''ctx-load!'' with: (Lisp call: ''root-get'' with: idx). Memory at: (Lisp at: ''st-roots'') + 8 put: idx. ^self primReturn: argc v: r8]. Memory at: (Lisp at: ''st-roots'') + 8 put: idx. ^1]. ^0]. [225] -> [s2 := self arg: argc i: 1. b4 := self arg: argc i: 2. ((Lisp call: ''bytes-obj?'' with: s2) and: [(self isInt: b4) and: [((self intVal: b4) >= 2) and: [(self intVal: b4) <= 36]]]) ifTrue: [len2 := self oopSize: s2. base := self intVal: b4. i11 := 0. neg := 0. v3 := 0. ok3 := 1. big := 0. (len2 > 0 and: [(self oopByteAt: s2 i: 0) = 45]) ifTrue: [neg := 1. i11 := 1]. i11 >= len2 ifTrue: [ok3 := 0]. [ok3 and: [i11 < len2]] whileTrue: [d := SysRtBase digitValue: (self oopByteAt: s2 i: i11). d >= base ifTrue: [ok3 := 0] ifFalse: [(Lisp call: ''lx-digit-fits?'' with: v3 with: d with: base with: neg) ifTrue: [v3 := (v3 * base) + d] ifFalse: [big := 1]]. i11 := i11 + 1]. ok3 not ifTrue: [^self primReturn: argc v: (Lisp at: ''st-nil'')]. (big and: [len2 > (Lisp at: ''lg-read-max'')]) ifTrue: [^0]. big ifTrue: [r9 := Lisp call: ''lg-read'' with: (self arg: argc i: 1) with: base. r9 ifTrue: [^self primReturn: argc v: r9]. ^0]. ^self primReturn: argc v: (self stInt: (neg ifTrue: [0 - v3] ifFalse: [v3]))]. ^0]. [223] -> [b5 := self arg: argc i: 1. ((self isInt: b5) and: [((self intVal: b5) >= 2) and: [(self intVal: b5) <= 36]]) not ifTrue: [^0]. (self isInt: rcv) ifTrue: [Lisp call: ''gc-ensure!'' with: 128. ^self primReturn: argc v: (self intString: (self intVal: (self arg: argc i: 0)) b: (self intVal: (self arg: argc i: 1)))]. ((Lisp call: ''large?'' with: rcv) and: [(self oopSize: rcv) <= (Lisp at: ''lg-print-max'')]) ifTrue: [^self primReturn: argc v: (Lisp call: ''lg-print-string'' with: rcv with: (self intVal: b5))]. ^0]. [224] -> [key := self arg: argc i: 1. cnt := self arg: argc i: 2. inner := self arg: argc i: 3. ((Lisp call: ''ptr-array?'' with: rcv) and: [(self isInt: cnt) and: [(inner = (Lisp at: ''st-true'') or: [inner = (Lisp at: ''st-false'')]) and: [(self isDbKeyOk: key) and: [(self intVal: cnt) <= (self oopSize: rcv)]]]]) ifTrue: [lo := 1. hi := inner = (Lisp at: ''st-true'') ifTrue: [self intVal: cnt] ifFalse: [(self intVal: cnt) + 1]. ok4 := 1. [ok4 and: [lo < hi]] whileTrue: [mid := (lo + hi) quo: 2. k10 := self oopAt: rcv i: mid - 1. (self isDbSameKind: k10 b: key) not ifTrue: [ok4 := 0] ifFalse: [inner = (Lisp at: ''st-true'') ifTrue: [(self dbKeyCmp: key b: k10) < 0 ifTrue: [hi := mid] ifFalse: [lo := mid + 1]] ifFalse: [(self dbKeyCmp: k10 b: key) < 0 ifTrue: [lo := mid + 1] ifFalse: [hi := mid]]]]. ok4 ifTrue: [^self primReturn: argc v: (self stInt: lo)]. ^0]. ^0]. [212] -> [sub2 := self arg: argc i: 1. ((Lisp call: ''bytes-obj?'' with: rcv) and: [(Lisp call: ''bytes-obj?'' with: sub2) and: [(self oopSize: sub2) > 0]]) ifTrue: [^self primReturn: argc v: (self stInt: (((Lisp call: ''u8-ascii?'' with: rcv) and: [Lisp call: ''u8-ascii?'' with: sub2]) ifTrue: [self ciFind: rcv + 24 n: (self oopSize: rcv) b: sub2 + 24 m: (self oopSize: sub2)] ifFalse: [Lisp call: ''ci-find-u'' with: rcv with: sub2]))]. ^0]. [176] -> [((self isPtr: rcv) and: [((self oopClass: rcv) = (Lisp at: ''cls-context'')) and: [Lisp call: ''smirror-ok?'' with: argc with: 1 with: ((Lisp call: ''class-obj?'' with: (self methOwner: (self oopAt: rcv i: self cMethod))) ifTrue: [self methOwner: (self oopAt: rcv i: self cMethod)] ifFalse: [0])]]) ifTrue: [m5 := self oopAt: rcv i: self cMethod. na := self methNargs: m5. nt := self methNtemps: m5. i12 := self methNargs: m5. Lisp call: ''st-irq-unwinding!'' with: (Lisp at: ''ip-ctx'') with: rcv. [i12 < (na + nt)] whileTrue: [self oopAtPut: rcv i: self cFixed + i12 v: (Lisp at: ''st-nil''). i12 := i12 + 1]. self oopAtPut: rcv i: self cPc v: (self stInt: 0). self oopAtPut: rcv i: self cSp v: (self stInt: (self cFixed + na) + nt). Lisp call: ''ctx-load!'' with: rcv. ^1]. ^0]. [141] -> [(argc = 1 and: [(self isPtr: rcv) and: [((self oopClass: rcv) = (Lisp at: ''cls-method'')) and: [((self methNargs: rcv) = 0) and: [self isRunnableDoit: rcv rcv: (self arg: argc i: 1)]]]]) ifTrue: [Lisp call: ''gc-ensure!'' with: 1024 + (8 * ((self cFixed + (self methNtemps: rcv)) + (self methStack: rcv))). m6 := self arg: argc i: 0. self oopAtPut: (Lisp at: ''ip-ctx'') i: (self argSlot: argc i: 0) v: (self arg: argc i: 1). Lisp at: ''ip-sp'' put: (Lisp at: ''ip-sp'') - 1. Lisp call: ''activate!'' with: m6 with: 0 with: (Lisp at: ''st-nil''). ^1]. (argc = 2 and: [(self isPtr: rcv) and: [((self oopClass: rcv) = (Lisp at: ''cls-method'')) and: [(self isPtr: (self arg: argc i: 2)) and: [((self oopClass: (self arg: argc i: 2)) = (Lisp at: ''cls-array'')) and: [((self oopSize: (self arg: argc i: 2)) = (self methNargs: rcv)) and: [self isRunnableDoit: rcv rcv: (self arg: argc i: 1)]]]]]]) ifTrue: [Lisp call: ''gc-ensure!'' with: 1024 + (8 * (((self cFixed + (self methNargs: rcv)) + (self methNtemps: rcv)) + (self methStack: rcv))). m7 := self arg: argc i: 0. self oopAtPut: (Lisp at: ''ip-ctx'') i: (self argSlot: argc i: 0) v: (self arg: argc i: 1). self oopAtPut: (Lisp at: ''ip-ctx'') i: (self argSlot: argc i: 1) v: (self arg: argc i: 2). Lisp at: ''ip-sp'' put: (Lisp at: ''ip-sp'') - 1. self activateFromArray: m7. ^1]. ^0]. [142] -> [((Lisp call: ''smirror-ok?'' with: argc with: 2 with: rcv) and: [Lisp call: ''class-obj?'' with: rcv]) ifTrue: [Lisp call: ''gc-ensure!'' with: 1024 + (16 * (self oopSize: (self oopAt: rcv i: self clsMethods))). ^self primReturn: argc v: (self stBool: (self classRemoveMethod: (self arg: argc i: 0) sel: (self arg: argc i: 1)))]. ^0]. [143] -> [^0]. [181] -> [^0]. [182] -> [^0]. [183] -> [^0]. [184] -> [(Lisp call: ''class-obj?'' with: rcv) ifTrue: [m11 := Lisp call: ''class-own-method'' with: rcv with: (self arg: argc i: 1). ^self primReturn: argc v: (m11 ifTrue: [m11] ifFalse: [(Lisp at: ''st-nil'')])]. ^0]. [185] -> [a7 := self arg: argc i: 1. ((Lisp call: ''smirror-ok?'' with: argc with: 2 with: rcv) and: [(Lisp call: ''class-obj?'' with: rcv) and: [((self oopClass: rcv) ~= (Lisp at: ''cls-metaclass'')) and: [(Lisp call: ''ptr-array?'' with: a7) and: [i14 := 0. ok5 := 1. [i14 < (self oopSize: a7)] whileTrue: [x := self oopAt: a7 i: i14. ((self isPtr: x) and: [((self oopClass: x) = (Lisp at: ''cls-assoc'')) and: [Lisp call: ''bytes-obj?'' with: (self oopAt: x i: 0)]]) not ifTrue: [ok5 := 0]. i14 := i14 + 1]. ok5]]]]) ifTrue: [self oopAtPut: rcv i: self clsCvars v: (Lisp call: ''frozen-table'' with: a7). Lisp call: ''mc-flush!''. ^self primReturn: argc v: rcv]. ^0]. [186] -> [(argc = 2 and: [(Lisp call: ''smirror-allows-specs?'' with: (self arg: argc i: 2) with: (self arg: argc i: 1)) and: [(self isReshapeSpecsOk: (self arg: argc i: 1)) and: [Lisp call: ''reshape-safe?'' with: argc]]]) ifTrue: [r14 := self reshape: (self arg: argc i: 1). r14 >= 0 ifTrue: [Lisp call: ''reshape-drop-stale!'' with: argc]. ^self primReturn: argc v: (self stInt: r14)]. ^0]. [187] -> [a8 := self arg: argc i: 1. ((Lisp call: ''ptr-array?'' with: rcv) and: [(Lisp call: ''ptr-array?'' with: a8) and: [((self oopSize: rcv) = (self oopSize: a8)) and: [i15 := 0. ok6 := 1. [i15 < (self oopSize: rcv)] whileTrue: [((self isReplaceable: (self oopAt: rcv i: i15)) not or: [(self isImm: (self oopAt: a8 i: i15)) or: [(self oopAt: rcv i: i15) = (self oopAt: a8 i: i15)]]) ifTrue: [ok6 := 0]. i15 := i15 + 1]. ok6]]]) ifTrue: [self becomeForward: rcv news: a8. ^self primReturn: argc v: (self arg: argc i: 0)]. ^0]. [298] -> [a9 := self arg: argc i: 1. ((Lisp call: ''ptr-array?'' with: rcv) and: [(Lisp call: ''ptr-array?'' with: a9) and: [(self oopSize: rcv) = (self oopSize: a9)]]) ifTrue: [k11 := self becomeCheck: rcv bs: a9. k11 >= 0 ifTrue: [self becomeBoth: argc k: k11. ^self primReturn: argc v: (self arg: argc i: 0)]. ^0]. ^0]. [188] -> [((Lisp call: ''bytes-obj?'' with: (self arg: argc i: 1)) and: [Lisp call: ''smirror-ok?'' with: argc with: 2 with: (self globalClassOf: (Lisp call: ''oop-cstr'' with: (self arg: argc i: 1)))]) ifTrue: [^self primReturn: argc v: (self stBool: (Lisp call: ''global-remove!'' with: (Lisp call: ''oop-cstr'' with: (self arg: argc i: 1))))]. ^0]. [189] -> [w := rcv. f4 := self arg: argc i: 1. lim := self arg: argc i: 2. ((self isPtr: w) and: [((self oopFmt: w) = 0) and: [((self oopSize: w) >= 3) and: [(f4 = (Lisp at: ''st-nil'') or: [Lisp call: ''class-obj?'' with: f4]) and: [(self isInt: lim) and: [((self intVal: lim) > 0) and: [(self intVal: lim) <= 1000000]]]]]]) ifTrue: [r15 := self heapWalkStep: w f: f4 lim: (self intVal: lim). r15 < 0 ifTrue: [^0]. ^self primReturn: argc v: (self stBool: r15 = 1)]. ^0]. [190] -> [Lisp call: ''gc-ensure!'' with: 64 + (8 * ((Lisp at: ''st-procs'') ifTrue: [self oopSize: (Lisp at: ''st-procs'')] ifFalse: [0])). k12 := 0. i16 := 0. (Lisp at: ''st-procs'') ifTrue: [[i16 < (self oopSize: (Lisp at: ''st-procs''))] whileTrue: [(self oopAt: (Lisp at: ''st-procs'') i: i16) ~= (Lisp at: ''st-nil'') ifTrue: [k12 := k12 + 1]. i16 := i16 + 1]]. r16 := Lisp call: ''array-new'' with: k12. j6 := 0. i16 := 0. (Lisp at: ''st-procs'') ifTrue: [[i16 < (self oopSize: (Lisp at: ''st-procs''))] whileTrue: [(self oopAt: (Lisp at: ''st-procs'') i: i16) ~= (Lisp at: ''st-nil'') ifTrue: [self oopAtPut: r16 i: j6 v: (self oopAt: (Lisp at: ''st-procs'') i: i16). j6 := j6 + 1]. i16 := i16 + 1]]. ^self primReturn: argc v: r16]. [200] -> [^0]. [144] -> [i18 := self arg: argc i: 1. o2 := argc = 2 ifTrue: [self arg: argc i: 2] ifFalse: [rcv]. ((self isInt: i18) and: [((self intVal: i18) >= 1) and: [((self intVal: i18) <= (self instSize: o2)) and: [(Lisp call: ''proxy?'' with: o2) not]]]) ifTrue: [^self primReturn: argc v: (self oopAt: o2 i: (self intVal: i18) - 1)]. ^0]. [145] -> [i19 := self arg: argc i: 1. ((self isInt: i19) and: [((self intVal: i19) >= 1) and: [((self intVal: i19) <= (self instSize: rcv)) and: [((self isFrozen: rcv) not) and: [(Lisp call: ''runtime-field?'' with: rcv with: (self intVal: i19) - 1 with: (self arg: argc i: 2)) not]]]]) ifTrue: [self barrier: rcv. self oopAtPut: rcv i: (self intVal: i19) - 1 v: (self arg: argc i: 2). ^self primReturn: argc v: (self arg: argc i: 2)]. ^0]. [146] -> [^self primReturn: argc v: (self stInt: (self instSize: (argc = 1 ifTrue: [self arg: argc i: 1] ifFalse: [rcv])))]. [148] -> [Lisp call: ''gc-ensure!'' with: 64 + (8 * (Lisp at: ''glob-count'')). k13 := 0. i20 := 0. [i20 < (Lisp at: ''glob-count'')] whileTrue: [(self isGlobalClass: (self oopAt: (self oopAt: (Lisp at: ''st-globals'') i: i20) i: 1)) ifTrue: [k13 := k13 + 1]. i20 := i20 + 1]. arr := Lisp call: ''array-new'' with: k13. j7 := 0. i20 := 0. [i20 < (Lisp at: ''glob-count'')] whileTrue: [v4 := self oopAt: (self oopAt: (Lisp at: ''st-globals'') i: i20) i: 1. (self isGlobalClass: v4) ifTrue: [self oopAtPut: arr i: j7 v: v4. j7 := j7 + 1]. i20 := i20 + 1]. ^self primReturn: argc v: arr]. [149] -> [^self primReturn: argc v: (self stInt: (Lisp at: ''class-gen''))]. [299] -> [v5 := (Lisp at: ''cat-loaded''). need := 64. i21 := 0. v5 = 0 ifTrue: [^self primReturn: argc v: (Lisp call: ''array-new'' with: 0)]. [i21 < (Memory at: v5 + 8)] whileTrue: [x2 := SysRtBase vecGet: v5 i: i21. x2 ifTrue: [need := (need + 40) + (Memory stringLength: x2)]. need := need + 8. i21 := i21 + 1]. Lisp call: ''gc-ensure!'' with: need. arr2 := Lisp call: ''array-new'' with: (Memory at: v5 + 8). i21 := 0. [i21 < (Memory at: v5 + 8)] whileTrue: [self oopAtPut: arr2 i: i21 v: (self stStringOrNil: (SysRtBase vecGet: v5 i: i21)). i21 := i21 + 1]. Lisp at: ''cat-loaded'' put: 0. ^self primReturn: argc v: arr2]. [157] -> [o3 := self arg: argc i: 1. ((Lisp call: ''bytes-obj?'' with: rcv) and: [Lisp call: ''bytes-obj?'' with: o3]) ifTrue: [n1 := self oopSize: rcv. n22 := self oopSize: o3. r18 := 0. r18 := Memory compare: rcv + 24 with: o3 + 24 count: (self min: n1 b: n22). r18 < 0 ifTrue: [r18 := -1] ifFalse: [r18 > 0 ifTrue: [r18 := 1]]. r18 = 0 ifTrue: [r18 := n1 < n22 ifTrue: [-1] ifFalse: [n1 > n22 ifTrue: [1] ifFalse: [0]]]. ^self primReturn: argc v: (self stInt: r18)]. ^0]} otherwise: [^(Lisp at: ''prim-unknown'')]
  ]
  SysRtReflect class >> isFrozen: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(self isPtr: o) and: [(Memory at: o + 16) bitAnd: 8]
  ]
  SysRtReflect class >> methOwner: m [
    <inline>
    <arg: #m type: ''Oop''>
    <returns: ''Oop''>
    ^self oopAt: m i: 6
  ]
  SysRtReflect class >> barrier: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^((Memory at: o + 16) bitAnd: 72) ifTrue: [Lisp call: ''barrier-hit!'' with: o] ifFalse: [0]
  ]
  SysRtReflect class >> methNargs: m [
    <inline>
    <arg: #m type: ''Oop''>
    ^self intVal: (self oopAt: m i: 0)
  ]
  SysRtReflect class >> methNtemps: m [
    <inline>
    <arg: #m type: ''Oop''>
    ^self intVal: (self oopAt: m i: 1)
  ]
  SysRtReflect class >> methStack: m [
    <inline>
    <arg: #m type: ''Oop''>
    ^self intVal: (self oopAt: m i: 2)
  ]
  SysRtReflect class >> oopAtPut: o i: i v: v [
    <inline>
    <barrier>
    <arg: #o type: ''Oop''>
    <arg: #v type: ''Oop''>
    | p |
    p := o + (24 + (8 * i)).
    Memory at: p put: v.
    ^Lisp call: ''wb-at!'' with: o with: p with: v
  ]
  SysRtReflect class >> mSource [ <constant> ^8 ]
  SysRtReflect class >> cFixed [ <constant> ^6 ]
  SysRtReflect class >> clsCvars [ <constant> ^7 ]
  SysRtReflect class >> cMethod [ <constant> ^3 ]
  SysRtReflect class >> cPc [ <constant> ^1 ]
  SysRtReflect class >> metaWatched [ <constant> ^64 ]
  SysRtReflect class >> cSp [ <constant> ^2 ]
  SysRtReflect class >> cSender [ <constant> ^0 ]
  SysRtReflect class >> cRcv [ <constant> ^4 ]
  SysRtReflect class >> mJit [ <constant> ^11 ]
  SysRtReflect class >> mLits [ <constant> ^3 ]
  SysRtReflect class >> mCode [ <constant> ^4 ]
  SysRtReflect class >> cOuter [ <constant> ^5 ]

  SysRtReflect class >> isFwdReplaced: v [
    <inline>
    <arg: #v type: ''Oop''>
    ^(self isPtr: v) and: [(Memory at: v + 16) bitAnd: 32]
  ]
  SysRtReflect class >> isYoung: v [
    <inline>
    <arg: #v type: ''Oop''>
    ^(v >= (Lisp at: ''nur-lo'')) and: [(v < (Lisp at: ''nur-hi'')) and: [self isPtr: v]]
  ]
  SysRtReflect class >> isLxDigitFits: v d: d radix: radix neg: neg [
    <lisp: ''lx-digit-fits?''>
    | lim |
    lim := neg ifTrue: [((Lisp at: ''lx-int-max'') - d) + 1] ifFalse: [(Lisp at: ''lx-int-max'') - d].
    ^v <= (lim quo: radix)
  ]

]' ]
  "55-world.lisp et 58-vmworld.lisp : mondes, VM enfants (demandes, réponses, Wire en primitives, scellé) ; étape 8 (#308) ; vmw-serve-raw! ajoutée à l'étape 10b (#310)"
  SysRuntime class >> worldSource [ ^'SysModule subclass: SysRtWorld [
  SysRtWorld class >> stPutc: c [
    <lisp: ''st-putc''>
    (Lisp at: ''vmw-out'') ifTrue: [^SysRtBase sbPutc: (Lisp at: ''vmw-out'') c: c].
    ^Sys putChar: c
  ]
  SysRtWorld class >> stPuts: s [
    <lisp: ''st-puts''>
    | i |
    i := 0.
    [Memory u8At: s + i] whileTrue: [self stPutc: (Memory u8At: s + i). i := i + 1]
  ]
  SysRtWorld class >> stFatal: code [
    <lisp: ''st-fatal!''>
    code = 2 ifTrue: [Sys trap: 2. ^0].
    code = 3 ifTrue: [Sys trap: 3. ^0].
    Sys trap: 9
  ]
  SysRtWorld class >> isWorldSealedDenied: n [
    <lisp: ''world-sealed-denied?''>
    ^n = 74 or: [(n = 77) or: [(n = 80) or: [(n = 140) or: [(n = 142) or: [(n = 143) or: [(n >= 185 and: [n <= 188]) or: [(n = 205) or: [(n = 237) or: [(n = 238) or: [n = 241]]]]]]]]]]
  ]
  SysRtWorld class >> kernelSourceNote: name src: src [
    <lisp: ''kernel-source-note!''>
    (Lisp at: ''kernel-sources'') = 0 ifTrue: [Lisp at: ''kernel-sources'' put: (SysRtBase vecNew)].
    SysRtBase vecPush: (Lisp at: ''kernel-sources'') x: name.
    ^SysRtBase vecPush: (Lisp at: ''kernel-sources'') x: src
  ]
  SysRtWorld class >> stLoadKernel: name src: src [
    <lisp: ''st-load-kernel!''>
    self kernelSourceNote: name src: src.
    ^self stLoadKernelSource: name src: src
  ]
  SysRtWorld class >> stLoadKernelSource: name src: src [
    <lisp: ''st-load-kernel-source!''>
    | r |
    Lisp at: ''load-unit'' put: name.
    r := Lisp call: ''st-load!'' with: src.
    Lisp at: ''load-unit'' put: 0.
    ^r
  ]
  SysRtWorld class >> kernelObjectItem [
    <lisp: ''kernel-object-item''>
    | len buf |
    len := Sys op: self bootOpItem p1: ''k'' l1: 1 p2: 0 l2: 0.
    len < 0 ifTrue: [^0].
    buf := SysRtBase xmalloc: len + 1.
    Sys op: self bootOpFetch p1: buf l1: len p2: 0 l2: 0.
    Memory u8At: buf + len put: 0.
    ^buf
  ]
  SysRtWorld class >> kernelRecompileNote: i [
    <lisp: ''kernel-recompile-note!''>
    (Lisp at: ''kernel-recompile'') = 0 ifTrue: [Lisp at: ''kernel-recompile'' put: (SysRtBase vecNew)].
    ^SysRtBase vecPush: (Lisp at: ''kernel-recompile'') x: i
  ]
  SysRtWorld class >> kernelLoader [
    <lisp: ''kernel-loader''>
    <returns: ''Oop''>
    ^self oopAt: (Lisp call: ''global-find'' with: ''StLoader'') i: 1
  ]
  SysRtWorld class >> kernelReload: src [
    <lisp: ''kernel-reload!''>
    (Lisp call: ''global-find'' with: ''StLoader'') = 0 ifTrue: [Lisp call: ''load-error!'' with: 0 with: ''no Smalltalk compiler in this kernel: the file cannot be compiled''. ^0].
    (Lisp call: ''st-send1'' with: (self kernelLoader) with: (Lisp call: ''st-symbol'' with: ''respondsTo:'') with: (Lisp call: ''st-symbol'' with: ''reloadKernelFile:'')) = (Lisp at: ''st-true'') ifTrue: [(Lisp call: ''st-send1'' with: (self kernelLoader) with: (Lisp call: ''st-symbol'' with: ''reloadKernelFile:'') with: (Lisp call: ''st-string'' with: src)) = (Lisp at: ''st-true'') ifTrue: [^1]. ^0].
    ^Lisp call: ''st-load-by-smalltalk!'' with: src
  ]
  SysRtWorld class >> stLoadKernelItems: nk [
    <lisp: ''st-load-kernel-items!''>
    | i |
    i := 0.
    [i < nk] whileTrue: [self kernelSourceNote: (Lisp call: ''boot-item'' with: 1 + (2 * i)) src: (Lisp call: ''boot-item'' with: 2 + (2 * i)). i := i + 1].
    ^self stLoadNotedKernel
  ]
  SysRtWorld class >> stLoadNotedKernel [
    <lisp: ''st-load-noted-kernel!''>
    | i r obj nk k |
    i := 0.
    r := -1.
    obj := self kernelObjectItem.
    nk := (Lisp at: ''kernel-sources'') ifTrue: [(Memory at: (Lisp at: ''kernel-sources'') + 8) quo: 2] ifFalse: [0].
    obj ifTrue: [r := Lisp call: ''kernel-object-load!'' with: obj].
    r < 0 ifTrue: [r := 1. i := 0. [r = 1 and: [i < nk]] whileTrue: [Lisp at: ''kernel-load-rank'' put: i + 1. r := self stLoadKernelSource: (SysRtBase vecGet: (Lisp at: ''kernel-sources'') i: 2 * i) src: (SysRtBase vecGet: (Lisp at: ''kernel-sources'') i: 1 + (2 * i)). i := i + 1]] ifFalse: [(r = 1 and: [(Lisp at: ''kernel-recompile'')]) ifTrue: [i := 0. [r = 1 and: [i < (Memory at: (Lisp at: ''kernel-recompile'') + 8)]] whileTrue: [k := SysRtBase vecGet: (Lisp at: ''kernel-recompile'') i: i. Lisp at: ''kernel-load-rank'' put: k + 1. Lisp at: ''load-unit'' put: (SysRtBase vecGet: (Lisp at: ''kernel-sources'') i: 2 * k). r := self kernelReload: (SysRtBase vecGet: (Lisp at: ''kernel-sources'') i: 1 + (2 * k)). Lisp at: ''load-unit'' put: 0. i := i + 1]. r = 1 ifTrue: [r := Lisp call: ''kernel-object-replay!'' with: obj with: (SysRtBase vecGet: (Lisp at: ''kernel-recompile'') i: 0)]]].
    obj ifTrue: [SysRtBase free: obj].
    ^r
  ]
  SysRtWorld class >> stKernelLoaded [
    <lisp: ''st-kernel-loaded!''>
    <returns: ''Oop''>
    | g |
    Lisp call: ''proxy-class''.
    g := Lisp call: ''global-find'' with: ''SystemOrganization''.
    (g ~= 0 and: [(self oopAt: g i: 1) ~= (Lisp at: ''st-nil'')]) ifTrue: [^Lisp call: ''st-send0'' with: (self oopAt: g i: 1) with: (Lisp call: ''st-symbol'' with: ''absorbLoaded'')].
    ^(0) as: ''Oop''
  ]
  SysRtWorld class >> kernelSource: name [
    <lisp: ''kernel-source''>
    | i r |
    i := 0.
    r := 0.
    [r = 0 and: [((Lisp at: ''kernel-sources'')) and: [i < (Memory at: (Lisp at: ''kernel-sources'') + 8)]]] whileTrue: [(SysRtBase strcmp: (SysRtBase vecGet: (Lisp at: ''kernel-sources'') i: i) b: name) = 0 ifTrue: [r := SysRtBase vecGet: (Lisp at: ''kernel-sources'') i: i + 1]. i := i + 2].
    ^r
  ]
  SysRtWorld class >> runPrim7: n argc: argc [
    <lisp: ''run-prim7!''>
    | a nm src count a2 i r s src2 idx ok savedCapture errs savedOk |
    n caseOf: {[210] -> [Lisp call: ''gc-ensure!'' with: 64. a := Lisp call: ''array-new'' with: 4. Lisp call: ''oop-at-put!'' with: a with: 0 with: (self stInt: ((Lisp at: ''heap-ptr'') - (Memory heapBase)) - (SysRtBase mfreeTotal)). Lisp call: ''oop-at-put!'' with: a with: 1 with: (self stInt: ((Memory heapEnd) - (Lisp at: ''heap-ptr'')) + (SysRtBase mfreeTotal)). Lisp call: ''oop-at-put!'' with: a with: 2 with: (self stInt: (Lisp call: ''dbg-code-size'')). Lisp call: ''oop-at-put!'' with: a with: 3 with: (self stInt: (SysRtBase mfreeTotal)). ^self primReturn: argc v: a]. [211] -> [^self primReturn: argc v: (self stBool: (Lisp at: ''st-boot-template''))]. [209] -> [^self primReturn: argc v: (self stBool: (Lisp at: ''vmw-booted''))]. [207] -> [nm := self arg: argc i: 1. (Lisp call: ''bytes-obj?'' with: nm) ifTrue: [src := self kernelSource: (Lisp call: ''oop-cstr'' with: nm). src = 0 ifTrue: [^self primReturn: argc v: (Lisp at: ''st-nil'')]. Lisp call: ''gc-ensure!'' with: 64 + (Memory stringLength: src). ^self primReturn: argc v: (Lisp call: ''st-string'' with: src)]. ^0]. [208] -> [count := (Lisp at: ''kernel-sources'') ifTrue: [(Memory at: (Lisp at: ''kernel-sources'') + 8) quo: 2] ifFalse: [0]. Lisp call: ''gc-ensure!'' with: (64 + (8 * count)) + (64 * count). a2 := Lisp call: ''array-new'' with: count. i := 0. Lisp call: ''root-add!'' with: a2. [i < count] whileTrue: [Lisp call: ''oop-at-put!'' with: (Lisp call: ''root-get'' with: (Memory at: (Lisp at: ''st-roots'') + 8) - 1) with: i with: (Lisp call: ''st-string'' with: (SysRtBase vecGet: (Lisp at: ''kernel-sources'') i: 2 * i)). i := i + 1]. r := Lisp call: ''root-get'' with: (Memory at: (Lisp at: ''st-roots'') + 8) - 1. Memory at: (Lisp at: ''st-roots'') + 8 put: (Memory at: (Lisp at: ''st-roots'') + 8) - 1. ^self primReturn: argc v: r]. [205] -> [^0]} otherwise: [^(Lisp at: ''prim-unknown'')]
  ]
  SysRtWorld class >> freezeGlobals [
    <lisp: ''vmw-freeze-globals!''>
    "(#337 : au scellé, les associations des globales sont gelées : STORE_GLOBAL et value: les refusent)"
    | i |
    i := 0.
    [i < (Lisp at: ''glob-count'')] whileTrue: [Lisp call: ''freeze!'' with: (self oopAt: (Lisp at: ''st-globals'') i: i). i := i + 1].
    ^0
  ]
  SysRtWorld class >> isVmwSealedDenied: n [
    <lisp: ''vmw-sealed-denied?''>
    n = 237 ifTrue: [^0].
    ^(self isWorldSealedDenied: n) or: [(n = 245) or: [n >= 267 and: [n <= 270]]]
  ]
  SysRtWorld class >> vmwIdStr: id [
    <lisp: ''vmw-id-str!''>
    (Lisp at: ''vmw-num'') = 0 ifTrue: [Lisp at: ''vmw-num'' put: (SysRtBase sbNew)].
    Memory at: (Lisp at: ''vmw-num'') + 8 put: 0.
    SysRtBase sbUint: (Lisp at: ''vmw-num'') n: id.
    ^(Lisp at: ''vmw-num'')
  ]
  SysRtWorld class >> vmwSysId: op id: id p: p l: l [
    <lisp: ''vmw-sys-id''>
    | b |
    b := self vmwIdStr: id.
    ^Sys op: op p1: (SysRtBase sbStr: b) l1: (SysRtBase sbLen: b) p2: p l2: l
  ]
  SysRtWorld class >> vmwChildShrink [
    <lisp: ''vmw-child-shrink!''>
    | ne |
    (Lisp at: ''gc-heap-initial'') > 0 ifTrue: [ne := self max: (self max: (Lisp at: ''sth-base'') + (Lisp at: ''gc-heap-initial'') b: (Lisp at: ''sth-base'') + ((2 * (((Lisp at: ''ol-free'') - (Lisp at: ''sth-base'')) - (Lisp at: ''fl-total''))) + (2 * ((Lisp at: ''nur-hi'') - (Lisp at: ''nur-lo''))))) b: (Lisp at: ''ol-free'') + (2 * ((Lisp at: ''nur-hi'') - (Lisp at: ''nur-lo''))). ne := (Lisp at: ''sth-base'') + (65536 * (((ne - (Lisp at: ''sth-base'')) + 65535) quo: 65536)). ((Lisp at: ''ol-limit'') = (Lisp at: ''sth-end'') and: [(ne < (Lisp at: ''sth-end'')) and: [((Lisp at: ''ol-free'') <= ne) and: [(Lisp at: ''gc-phase'') ~= 2 or: [(Lisp at: ''sw-pos'') <= (Lisp at: ''ol-free'')]]]]) ifTrue: [Lisp at: ''sth-end'' put: ne. Lisp at: ''ol-limit'' put: ne. Lisp call: ''gc-reserve-setup!''. Lisp at: ''gc-trigger'' put: ((Lisp at: ''gc-eager'') ifTrue: [(Lisp at: ''sth-end'')] ifFalse: [self max: (Lisp at: ''gc-want'') + (2 * ((Lisp at: ''nur-hi'') - (Lisp at: ''nur-lo''))) b: ((Lisp call: ''old-free-bytes'') quo: 2)]). ^0]. ^0].
    ^0
  ]
  SysRtWorld class >> vmwChildReset [
    <lisp: ''vmw-child-reset!''>
    | i p |
    Lisp at: ''vmw-child'' put: 1.
    self vmwChildShrink.
    Lisp at: ''sth-max'' put: (Lisp at: ''sth-end'').
    Lisp at: ''low-space-sem'' put: 0.
    Lisp at: ''low-space-spare-on'' put: 0.
    Lisp at: ''gc-runaway-fatal'' put: 1.
    Lisp at: ''opt-threshold'' put: 0.
    Lisp at: ''opt-hits'' put: 0.
    Lisp at: ''opt-countdown'' put: 0.
    Lisp at: ''opt-sem'' put: 0.
    Lisp at: ''opt-qn'' put: 0.
    Lisp at: ''stjit-profiling'' put: 0.
    (Lisp at: ''st-procs'') ifTrue: [i := 0. [i < (self oopSize: (Lisp at: ''st-procs''))] whileTrue: [p := self oopAt: (Lisp at: ''st-procs'') i: i. (p ~= (Lisp at: ''st-nil'') and: [p ~= (Lisp at: ''ip-proc'')]) ifTrue: [Lisp call: ''proc-set-state!'' with: p with: 5. Lisp call: ''oop-at-put!'' with: (Lisp at: ''st-procs'') with: i with: (Lisp at: ''st-nil'')]. i := i + 1]].
    (Lisp at: ''ip-proc'') ~= 0 ifTrue: [Lisp call: ''oop-at-put!'' with: (Lisp at: ''ip-proc'') with: 6 with: (self stInt: 1)].
    Lisp at: ''st-idle-proc'' put: 0.
    Lisp at: ''st-input-sem'' put: 0.
    Lisp at: ''st-next-deadline'' put: 0.
    Lisp call: ''st-irq-key!'' with: 0.
    ^Lisp call: ''st-retune!''
  ]
  SysRtWorld class >> isVmwOpt: opts w: w [
    <lisp: ''vmw-opt?''>
    <arg: #opts type: ''Oop''>
    | n k i found j |
    n := self oopSize: opts.
    k := SysRtBase strlen: w.
    i := 0.
    found := 0.
    [found not and: [(i + k) <= n]] whileTrue: [((i = 0 or: [(self oopByteAt: opts i: i - 1) = 32]) and: [(i + k) = n or: [(self oopByteAt: opts i: i + k) = 32]]) ifTrue: [j := 0. [j < k and: [(self oopByteAt: opts i: i + j) = (Memory u8At: w + j)]] whileTrue: [j := j + 1]. j = k ifTrue: [found := 1]]. i := i + 1].
    ^found
  ]
  SysRtWorld class >> vmwSpawn: opts [
    <lisp: ''vmw-spawn!''>
    <arg: #opts type: ''Oop''>
    | b shared r h |
    b := SysRtBase sbNew.
    shared := self isVmwOpt: opts w: ''shared''.
    "le texte est refait tant que heap-ptr a bougé en l écrivant : un tampon qui grandit après la
     valeur notée prend un bloc au-delà, que la copie n a pas ; son free dans la copie (en-tête à 0)
     écrivait avant mfree-heads, dans la dernière chaîne du programme"
    h := -1.
    [h = (Lisp at: ''heap-ptr'')] whileFalse: [
      h := Lisp at: ''heap-ptr''.
      SysRtBase sbReset: b.
      SysRtBase sbPutn: b p: opts + 24 k: (self oopSize: opts).
      SysRtBase sbPutc: b c: 32.
      SysRtBase sbInt: b n: h.
      SysRtBase sbPutc: b c: 32.
      SysRtBase sbInt: b n: (Memory heapEnd).
      SysRtBase sbPutc: b c: 32.
      SysRtBase sbInt: b n: (Lisp at: ''om-free'').
      SysRtBase sbPutc: b c: 32.
      SysRtBase sbInt: b n: (Lisp at: ''om-limit'').
      (Lisp at: ''ol-free'') < (Lisp at: ''ol-limit'') ifTrue: [SysRtBase sbPutc: b c: 32. SysRtBase sbInt: b n: (Lisp at: ''ol-free''). SysRtBase sbPutc: b c: 32. SysRtBase sbInt: b n: (Lisp at: ''ol-limit'')].
      Lisp call: ''heap-reserved-skip!'' with: b].
    r := Sys op: (Lisp at: ''vmw-op-spawn'') p1: (SysRtBase sbStr: b) l1: (SysRtBase sbLen: b) p2: 0 l2: 0.
    SysRtBase sbFree: b.
    r = 0 ifTrue: [self vmwChildReset. shared ifTrue: [Lisp call: ''gc-share!'']].
    ^r
  ]
  SysRtWorld class >> vmwDigest [
    <lisp: ''vmw-digest!''>
    | b r |
    b := SysRtBase sbNew.
    SysRtBase sbInt: b n: (Lisp at: ''heap-ptr'').
    SysRtBase sbPutc: b c: 32.
    SysRtBase sbInt: b n: (Memory heapEnd).
    SysRtBase sbPutc: b c: 32.
    SysRtBase sbInt: b n: (Lisp at: ''om-free'').
    SysRtBase sbPutc: b c: 32.
    SysRtBase sbInt: b n: (Lisp at: ''om-limit'').
    (Lisp at: ''ol-free'') < (Lisp at: ''ol-limit'') ifTrue: [SysRtBase sbPutc: b c: 32. SysRtBase sbInt: b n: (Lisp at: ''ol-free''). SysRtBase sbPutc: b c: 32. SysRtBase sbInt: b n: (Lisp at: ''ol-limit'')].
    Lisp call: ''heap-reserved-skip!'' with: b.
    r := Sys op: 91 p1: (SysRtBase sbStr: b) l1: (SysRtBase sbLen: b) p2: 0 l2: 0.
    SysRtBase sbFree: b.
    ^r
  ]
  SysRtWorld class >> isVmwStr: o [
    <lisp: ''vmw-str?''>
    <arg: #o type: ''Oop''>
    ^(self isPtr: o) and: [(self oopFmt: o) = self fmtBytes]
  ]
  SysRtWorld class >> vmwSnapshotOp: argc [
    <lisp: ''vmw-snapshot-op!''>
    | t d r s |
    t := self arg: argc i: 2.
    d := argc = 3 ifTrue: [self arg: argc i: 3] ifFalse: [(Lisp at: ''st-nil'')].
    ((self isVmwStr: t) not or: [((self oopSize: t) = 0) or: [d ~= (Lisp at: ''st-nil'') and: [(self isVmwStr: d) not]]]) ifTrue: [^0].
    r := d ~= (Lisp at: ''st-nil'') ifTrue: [Sys op: 93 p1: t + 24 l1: (self oopSize: t) p2: d + 24 l2: (self oopSize: d)] ifFalse: [Sys op: 93 p1: t + 24 l1: (self oopSize: t) p2: 0 l2: 0].
    (r < 0 or: [(self oopByteAt: t i: 0) ~= 114]) ifTrue: [^self primReturn: argc v: (self stInt: r)].
    Lisp call: ''gc-ensure!'' with: r + 64.
    s := Lisp call: ''oop-alloc'' with: (Lisp at: ''cls-string'') with: self fmtBytes with: r.
    Sys op: (Lisp at: ''vmw-op-fetch'') p1: s + 24 l1: r p2: 0 l2: 0.
    ^self primReturn: argc v: s
  ]
  SysRtWorld class >> vmwVarint: b n: n [
    <lisp: ''vmw-varint!''>
    | n2 |
    n2 := n.
    [n2 >= 128] whileTrue: [SysRtBase sbPutc: b c: (n2 rem: 128) + 128. n2 := n2 quo: 128].
    ^SysRtBase sbPutc: b c: n2
  ]
  SysRtWorld class >> vmwZigzag: b v: v [
    <lisp: ''vmw-zigzag!''>
    | u first r |
    u := v < 0 ifTrue: [(v + 1) negated] ifFalse: [v].
    first := ((u rem: 64) * 2) + (v < 0 ifTrue: [1] ifFalse: [0]).
    r := u quo: 64.
    r = 0 ifTrue: [^SysRtBase sbPutc: b c: first].
    SysRtBase sbPutc: b c: first + 128.
    ^self vmwVarint: b n: r
  ]
  SysRtWorld class >> vmwWireBytes: b tag: tag p: p n: n [
    <lisp: ''vmw-wire-bytes!''>
    SysRtBase sbPutc: b c: tag.
    self vmwVarint: b n: n.
    ^SysRtBase sbPutn: b p: p k: n
  ]
  SysRtWorld class >> vmwWireCstr: b s: s [
    <lisp: ''vmw-wire-cstr!''>
    ^self vmwWireBytes: b tag: 4 p: s n: (Memory stringLength: s)
  ]
  SysRtWorld class >> vmwWire: b v: v d: d [
    <lisp: ''vmw-wire!''>
    <arg: #v type: ''Oop''>
    | k i ok |
    d > 64 ifTrue: [^0].
    v = (Lisp at: ''st-nil'') ifTrue: [SysRtBase sbPutc: b c: 0. ^1].
    v = (Lisp at: ''st-true'') ifTrue: [SysRtBase sbPutc: b c: 1. ^1].
    v = (Lisp at: ''st-false'') ifTrue: [SysRtBase sbPutc: b c: 2. ^1].
    (self isInt: v) ifTrue: [SysRtBase sbPutc: b c: 3. self vmwZigzag: b v: (self intVal: v). ^1].
    (Lisp call: ''float-value?'' with: v) ifTrue: [k := Lisp call: ''fl-text!'' with: (Lisp call: ''float-bits'' with: v). SysRtBase sbPutc: b c: 9. self vmwVarint: b n: k. SysRtBase sbPutn: b p: (Lisp at: ''fl-buf'') + 8 k: k. ^1].
    (Lisp call: ''large?'' with: v) ifTrue: [SysRtBase sbPutc: b c: 10. self vmwVarint: b n: (2 * (self oopSize: v)) + ((Lisp call: ''lg-neg?'' with: v) ifTrue: [1] ifFalse: [0]). SysRtBase sbPutn: b p: v + 24 k: (self oopSize: v). ^1].
    (self oopClass: v) = (Lisp at: ''cls-symbol'') ifTrue: [(Lisp call: ''global-symbol?'' with: v) ifTrue: [self vmwWireBytes: b tag: 5 p: ((v + 24) as: ''Word'') n: (self oopSize: v). ^1]. ^0].
    (self oopClass: v) = (Lisp at: ''cls-string'') ifTrue: [self vmwWireBytes: b tag: 4 p: ((v + 24) as: ''Word'') n: (self oopSize: v). ^1].
    (self oopClass: v) = (Lisp at: ''cls-bytearray'') ifTrue: [self vmwWireBytes: b tag: 8 p: ((v + 24) as: ''Word'') n: (self oopSize: v). ^1].
    (self oopClass: v) = (Lisp at: ''cls-character'') ifTrue: [SysRtBase sbPutc: b c: 7. self vmwVarint: b n: (self intVal: (self oopAt: v i: 0)). ^1].
    (self oopClass: v) = (Lisp at: ''cls-array'') ifTrue: [SysRtBase sbPutc: b c: 6. self vmwVarint: b n: (self oopSize: v). i := 0. ok := 1. [ok and: [i < (self oopSize: v)]] whileTrue: [ok := self vmwWire: b v: (self oopAt: v i: i) d: d + 1. i := i + 1]. ^ok].
    ^0
  ]
  SysRtWorld class >> vmwReplyBegin: n kind: kind [
    <lisp: ''vmw-reply-begin!''>
    (Lisp at: ''vmw-reply'') = 0 ifTrue: [Lisp at: ''vmw-reply'' put: (SysRtBase sbNew)].
    Memory at: (Lisp at: ''vmw-reply'') + 8 put: 0.
    SysRtBase sbPutc: (Lisp at: ''vmw-reply'') c: 6.
    self vmwVarint: (Lisp at: ''vmw-reply'') n: n.
    ^self vmwWireBytes: (Lisp at: ''vmw-reply'') tag: 5 p: kind n: (Memory stringLength: kind)
  ]
  SysRtWorld class >> vmwReplySend [
    <lisp: ''vmw-reply-send!''>
    ((Lisp at: ''vmw-lisp-quota'') > 0 and: [((Lisp at: ''heap-ptr'') - (Lisp at: ''vmw-lisp-mark'')) > (Lisp at: ''vmw-lisp-quota'')]) ifTrue: [Sys trap: 4].
    ^self vmwSysId: (Lisp at: ''vmw-op-send'') id: 0 p: (SysRtBase sbStr: (Lisp at: ''vmw-reply'')) l: (SysRtBase sbLen: (Lisp at: ''vmw-reply''))
  ]
  SysRtWorld class >> vmwOutCstr [
    <lisp: ''vmw-out-cstr''>
    SysRtBase sbPutc: (Lisp at: ''vmw-out'') c: 0.
    Memory at: (Lisp at: ''vmw-out'') + 8 put: (SysRtBase sbLen: (Lisp at: ''vmw-out'')) - 1.
    ^SysRtBase sbStr: (Lisp at: ''vmw-out'')
  ]
  SysRtWorld class >> vmwSendError: msg [
    <lisp: ''vmw-send-error!''>
    self vmwReplyBegin: 3 kind: ''error''.
    self vmwWireCstr: (Lisp at: ''vmw-reply'') s: msg.
    self vmwWireBytes: (Lisp at: ''vmw-reply'') tag: 4 p: (SysRtBase sbStr: (Lisp at: ''vmw-out'')) n: (SysRtBase sbLen: (Lisp at: ''vmw-out'')).
    ^self vmwReplySend
  ]
  SysRtWorld class >> vmwSendOk: v ps: ps [
    <lisp: ''vmw-send-ok!''>
    <arg: #v type: ''Oop''>
    <arg: #ps type: ''Oop''>
    | mark |
    self vmwReplyBegin: 4 kind: ''ok''.
    mark := SysRtBase sbLen: (Lisp at: ''vmw-reply'').
    (self vmwWire: (Lisp at: ''vmw-reply'') v: v d: 0) = 0 ifTrue: [Memory at: (Lisp at: ''vmw-reply'') + 8 put: mark. SysRtBase sbPutc: (Lisp at: ''vmw-reply'') c: 0].
    ps = (Lisp at: ''st-nil'') ifTrue: [self vmwWireCstr: (Lisp at: ''vmw-reply'') s: ''nil''] ifFalse: [self vmwWireBytes: (Lisp at: ''vmw-reply'') tag: 4 p: ((ps + 24) as: ''Word'') n: (self oopSize: ps)].
    self vmwWireBytes: (Lisp at: ''vmw-reply'') tag: 4 p: (SysRtBase sbStr: (Lisp at: ''vmw-out'')) n: (SysRtBase sbLen: (Lisp at: ''vmw-out'')).
    ^self vmwReplySend
  ]
  SysRtWorld class >> vmwSendCompileError: msg [
    <lisp: ''vmw-send-compile-error!''>
    | b |
    b := SysRtBase sbNew.
    SysRtBase sbPuts: b s: ''erreur de compilation : ''.
    SysRtBase sbPuts: b s: msg.
    ^self vmwSendError: (SysRtBase sbStr: b)
  ]
  SysRtWorld class >> vmwEval: src [
    <lisp: ''vmw-eval!''>
    | r |
    (Lisp call: ''global-find'' with: ''StCompiler'') ifTrue: [self vmwEvalIn: src] ifFalse: [r := SysRtBase regionEnter. self vmwEvalIn: src. SysRtBase regionLeave: r]
  ]
  SysRtWorld class >> vmwEvalIn: src [
    <lisp: ''vmw-eval-in!''>
    | b node m |
    b := SysRtBase sbNew.
    SysRtBase sbPuts: b s: ''| worldValue worldError |''.
    SysRtBase sbPutc: b c: 10.
    SysRtBase sbPuts: b s: ''worldValue := [[''.
    SysRtBase sbPutc: b c: 10.
    SysRtBase sbPuts: b s: src.
    SysRtBase sbPutc: b c: 10.
    SysRtBase sbPuts: b s: ''] value] on: Error do: [:e | worldError := e messageText. nil].''.
    SysRtBase sbPutc: b c: 10.
    SysRtBase sbPuts: b s: ''{worldValue. [worldValue printString] on: Error do: [:e | ''''an object'''']. worldError}''.
    Lisp at: ''st-abort'' put: 0.
    Lisp call: ''gc-ensure!'' with: 65536 + (64 * (SysRtBase sbLen: b)).
    (Lisp call: ''global-find'' with: ''StCompiler'') ifTrue: [self vmwEvalBySmalltalk: (SysRtBase sbStr: b). ^0].
    ^self vmwSendCompileError: ''no Smalltalk compiler in this kernel''
  ]
  SysRtWorld class >> vmwEvalBySmalltalk: src [
    <lisp: ''vmw-eval-by-smalltalk!''>
    | m t |
    m := Lisp call: ''st-send2'' with: (self oopAt: (Lisp call: ''global-find'' with: ''StCompiler'') i: 1) with: (Lisp call: ''st-symbol'' with: ''compileDoItOrError:in:'') with: (Lisp call: ''st-string'' with: src) with: (Lisp at: ''cls-undefined'').
    (Lisp at: ''st-abort'') ~= 0 ifTrue: [^self vmwSendError: ''évaluation abandonnée''].
    ((self isPtr: m) and: [(self oopClass: m) = (Lisp at: ''cls-method'')]) ifTrue: [(Lisp call: ''method-verify-top!'' with: m with: (Lisp at: ''cls-undefined'')) ifTrue: [^self vmwEvalResult: (Lisp call: ''st-run-method'' with: m with: (Lisp at: ''st-nil''))]. ^self vmwSendCompileError: (Lisp at: ''vf-msg'')].
    t := Lisp call: ''st-send0'' with: m with: (Lisp call: ''st-symbol'' with: ''messageText'').
    ^self vmwSendCompileError: ((self isVmwStr: t) ifTrue: [Lisp call: ''oop-cstr'' with: t] ifFalse: [''compile error''])
  ]
  SysRtWorld class >> vmwEvalResult: r [
    <lisp: ''vmw-eval-result!''>
    <arg: #r type: ''Oop''>
    | e |
    ((self isInt: r) or: [((self oopClass: r) ~= (Lisp at: ''cls-array'')) or: [(self oopSize: r) < 3]]) ifTrue: [^self vmwSendError: ''évaluation abandonnée''].
    (self oopAt: r i: 2) ~= (Lisp at: ''st-nil'') ifTrue: [e := self oopAt: r i: 2. ^self vmwSendError: ((self isVmwStr: e) ifTrue: [Lisp call: ''oop-cstr'' with: e] ifFalse: [''error''])].
    ^self vmwSendOk: (self oopAt: r i: 0) ps: (self oopAt: r i: 1)
  ]
  SysRtWorld class >> vmwEvalObject: text [
    <lisp: ''vmw-eval-object!''>
    | errs saved ok |
    (Memory u8At: text + 0) = 33 ifTrue: [^self vmwSendCompileError: text + 1].
    errs := SysRtBase sbNew.
    saved := (Lisp at: ''load-capture'').
    ok := 0.
    Lisp at: ''load-capture'' put: errs.
    Lisp at: ''st-abort'' put: 0.
    Lisp at: ''st-result'' put: (Lisp at: ''st-nil'').
    ok := Lisp call: ''kernel-object-doit!'' with: text.
    Lisp at: ''load-capture'' put: saved.
    ok < 0 ifTrue: [^self vmwEval: (text + (Memory stringLength: text)) + 1].
    (ok ~= 1 or: [(SysRtBase sbLen: errs) > 0]) ifTrue: [SysRtBase sbPutc: errs c: 0. ^self vmwSendCompileError: (SysRtBase sbStr: errs)].
    ^self vmwEvalResult: (Lisp at: ''st-result'')
  ]
  SysRtWorld class >> vmwLoad: src [
    <lisp: ''vmw-load!''>
    | errs saved ok |
    errs := SysRtBase sbNew.
    saved := (Lisp at: ''load-capture'').
    ok := 0.
    Lisp at: ''load-capture'' put: errs.
    Lisp at: ''st-abort'' put: 0.
    ok := Lisp call: ''st-load!'' with: src.
    Lisp at: ''load-capture'' put: saved.
    (ok and: [(SysRtBase sbLen: errs) = 0]) ifTrue: [^self vmwSendOk: (Lisp at: ''st-nil'') ps: (Lisp at: ''st-nil'')].
    SysRtBase sbPutc: errs c: 0.
    ^self vmwSendError: (SysRtBase sbStr: errs)
  ]
  SysRtWorld class >> vmwOnMsg: n [
    <lisp: ''vmw-on-msg''>

  ]
  SysRtWorld class >> atoiDec: s [
    <lisp: ''atoi-dec''>
    | v i |
    v := 0.
    i := 0.
    [(Memory u8At: s + i) >= 48 and: [(Memory u8At: s + i) <= 57]] whileTrue: [v := (v * 10) + ((Memory u8At: s + i) - 48). i := i + 1].
    ^v
  ]
  SysRtWorld class >> vmwFreshMain [
    <lisp: ''vmw-fresh-main!''>
    | n ok errs m |
    Lisp at: ''vmw-booted'' put: 1.
    Lisp at: ''vmw-child'' put: 1.
    Lisp at: ''vmw-out'' put: (SysRtBase sbNew).
    Lisp call: ''om-init!'' with: (Lisp call: ''boot-int'' with: (Lisp call: ''boot-item'' with: 0) with: 0).
    n := 0.
    ok := 1.
    errs := SysRtBase sbNew.
    [Lisp call: ''boot-item'' with: 1 + (2 * n)] whileTrue: [self kernelSourceNote: (Lisp call: ''boot-item'' with: 1 + (2 * n)) src: (Lisp call: ''boot-item'' with: 2 + (2 * n)). n := n + 1].
    Lisp at: ''load-capture'' put: errs.
    Lisp at: ''st-abort'' put: 0.
    Lisp at: ''kernel-object-only'' put: 1.
    ok := self stLoadNotedKernel.
    Lisp at: ''load-capture'' put: 0.
    (Lisp call: ''global-find'' with: ''StLoader'') ifTrue: [Lisp at: ''st-compiler'' put: 1].
    (ok = 1 and: [(SysRtBase sbLen: errs) = 0]) ifTrue: [self vmwSendOk: (Lisp at: ''st-nil'') ps: (Lisp at: ''st-nil'')] ifFalse: [m := SysRtBase sbNew. SysRtBase sbPutc: m c: 64. SysRtBase sbInt: m n: ((Lisp at: ''kernel-load-rank'') ifTrue: [(Lisp at: ''kernel-load-rank'')] ifFalse: [1]). SysRtBase sbPutc: m c: 32. SysRtBase sbPutn: m p: (SysRtBase sbStr: errs) k: (SysRtBase sbLen: errs). self vmwSendError: (SysRtBase sbStr: m)].
    ^Lisp call: ''vmw-serve-raw!''
  ]
  SysRtWorld class >> wdByte [
    <lisp: ''wd-byte''>
    | b |
    (Lisp at: ''wd-pos'') >= (Lisp at: ''wd-end'') ifTrue: [^-1].
    b := Memory u8At: (Lisp at: ''wd-base'') + (Lisp at: ''wd-pos'').
    Lisp at: ''wd-pos'' put: (Lisp at: ''wd-pos'') + 1.
    ^b
  ]
  SysRtWorld class >> wdVarint [
    <lisp: ''wd-varint''>
    | n m k b bad |
    n := 0.
    m := 1.
    k := 0.
    b := 128.
    bad := 0.
    [bad not and: [b >= 128]] whileTrue: [b := self wdByte. k := k + 1. (b < 0 or: [k > 5]) ifTrue: [bad := 1] ifFalse: [n := n + ((b rem: 128) * m). m := m * 128]].
    bad ifTrue: [^-1].
    ^n
  ]
  SysRtWorld class >> wdZigzag [
    <lisp: ''wd-zigzag''>
    | f u n m k b r |
    f := self wdByte.
    u := 0.
    n := 0.
    m := 1.
    k := 0.
    b := 128.
    r := 0.
    f < 0 ifTrue: [Lisp at: ''wd-ok'' put: 0. ^0].
    u := (f rem: 128) quo: 2.
    f >= 128 ifTrue: [[(Lisp at: ''wd-ok'') and: [b >= 128]] whileTrue: [b := self wdByte. k := k + 1. (b < 0 or: [k > 8]) ifTrue: [Lisp at: ''wd-ok'' put: 0] ifFalse: [n := (n + (((b rem: 128) * m) ifOverflow: [0])) ifOverflow: [0]. b >= 128 ifTrue: [m := (m * 128) ifOverflow: [0]]]]. u := (u + ((n * 64) ifOverflow: [-1])) ifOverflow: [-1]. u < 0 ifTrue: [Lisp at: ''wd-ok'' put: 0]].
    r := (f rem: 2) = 1 ifTrue: [(u negated) - 1] ifFalse: [u].
    (r > 4611686018427387903 or: [r < -4611686018427387904]) ifTrue: [Lisp at: ''wd-ok'' put: 0].
    ^r
  ]
  SysRtWorld class >> wdScan: d [
    <lisp: ''wd-scan''>
    | t n i ok |
    Lisp at: ''wd-count'' put: (Lisp at: ''wd-count'') + 1.
    (d > 64 or: [(Lisp at: ''wd-count'') > 100000]) ifTrue: [^0].
    t := self wdByte.
    n := 0.
    i := 0.
    ok := 1.
    t < 0 ifTrue: [^0].
    t <= 2 ifTrue: [^1].
    t = 3 ifTrue: [self wdZigzag. ^(Lisp at: ''wd-ok'')].
    (t = 4 or: [(t = 5) or: [t = 8]]) ifTrue: [n := self wdVarint. (n < 0 or: [n > ((Lisp at: ''wd-end'') - (Lisp at: ''wd-pos''))]) ifTrue: [^0]. t = 5 ifTrue: [[i < n] whileTrue: [(Memory u8At: ((Lisp at: ''wd-base'') + (Lisp at: ''wd-pos'')) + i) = 0 ifTrue: [ok := 0]. i := i + 1]]. Lisp at: ''wd-pos'' put: (Lisp at: ''wd-pos'') + n. Lisp at: ''wd-bytes'' put: ((Lisp at: ''wd-bytes'') + 32) + n. ^ok].
    t = 7 ifTrue: [n := self wdVarint. (n < 0 or: [n > 1114111]) ifTrue: [^0]. Lisp at: ''wd-bytes'' put: (Lisp at: ''wd-bytes'') + 32. ^1].
    t = 9 ifTrue: [n := self wdVarint. (n < 0 or: [(n > 64) or: [n > ((Lisp at: ''wd-end'') - (Lisp at: ''wd-pos''))]]) ifTrue: [^0]. (Float read: (Lisp at: ''wd-base'') + (Lisp at: ''wd-pos'') count: n) = -1 ifTrue: [^0]. Lisp at: ''wd-pos'' put: (Lisp at: ''wd-pos'') + n. Lisp at: ''wd-bytes'' put: (Lisp at: ''wd-bytes'') + 32. ^1].
    t = 10 ifTrue: [n := self wdVarint. (n < 0 or: [((n quo: 2) > (Lisp at: ''lg-max'')) or: [(n quo: 2) > ((Lisp at: ''wd-end'') - (Lisp at: ''wd-pos''))]]) ifTrue: [^0]. Lisp at: ''wd-pos'' put: (Lisp at: ''wd-pos'') + (n quo: 2). Lisp at: ''wd-bytes'' put: (Lisp at: ''wd-bytes'') + (Lisp call: ''lg-room'' with: (n quo: 2)). ^1].
    t = 6 ifTrue: [n := self wdVarint. (n < 0 or: [n > ((Lisp at: ''wd-end'') - (Lisp at: ''wd-pos''))]) ifTrue: [^0]. Lisp at: ''wd-bytes'' put: ((Lisp at: ''wd-bytes'') + 32) + (8 * n). [ok and: [i < n]] whileTrue: [ok := self wdScan: d + 1. i := i + 1]. ^ok].
    ^0
  ]
  SysRtWorld class >> wdBytesObj: cls n: n [
    <lisp: ''wd-bytes-obj''>
    <returns: ''Oop''>
    <arg: #cls type: ''Oop''>
    | o |
    o := Lisp call: ''oop-alloc'' with: cls with: self fmtBytes with: n.
    SysRtBase memcpy: o + 24 src: (Lisp at: ''wd-base'') + (Lisp at: ''wd-pos'') n: n.
    Lisp at: ''wd-pos'' put: (Lisp at: ''wd-pos'') + n.
    ^o
  ]
  SysRtWorld class >> wdBuild [
    <lisp: ''wd-build''>
    <returns: ''Oop''>
    | t n i w o a |
    t := self wdByte.
    n := 0.
    i := 0.
    t = 0 ifTrue: [^(Lisp at: ''st-nil'')].
    t = 1 ifTrue: [^(Lisp at: ''st-true'')].
    t = 2 ifTrue: [^(Lisp at: ''st-false'')].
    t = 3 ifTrue: [^self stInt: (self wdZigzag)].
    t = 4 ifTrue: [^self wdBytesObj: (Lisp at: ''cls-string'') n: (self wdVarint)].
    t = 8 ifTrue: [^self wdBytesObj: (Lisp at: ''cls-bytearray'') n: (self wdVarint)].
    t = 5 ifTrue: [n := self wdVarint. (Lisp at: ''wire-sym-b'') = 0 ifTrue: [Lisp at: ''wire-sym-b'' put: (SysRtBase sbNew)]. Memory at: (Lisp at: ''wire-sym-b'') + 8 put: 0. SysRtBase sbPutn: (Lisp at: ''wire-sym-b'') p: (Lisp at: ''wd-base'') + (Lisp at: ''wd-pos'') k: n. SysRtBase sbPutc: (Lisp at: ''wire-sym-b'') c: 0. Lisp at: ''wd-pos'' put: (Lisp at: ''wd-pos'') + n. ^Lisp call: ''st-symbol'' with: (SysRtBase sbStr: (Lisp at: ''wire-sym-b''))].
    t = 7 ifTrue: [^Lisp call: ''st-char'' with: (self wdVarint)].
    t = 9 ifTrue: [n := self wdVarint. w := Float read: (Lisp at: ''wd-base'') + (Lisp at: ''wd-pos'') count: n. Lisp at: ''wd-pos'' put: (Lisp at: ''wd-pos'') + n. ^Lisp call: ''float-obj'' with: w].
    t = 10 ifTrue: [n := self wdVarint. o := Lisp call: ''lg-make'' with: (Lisp at: ''wd-base'') + (Lisp at: ''wd-pos'') with: (n quo: 2) with: (n rem: 2) = 1. Lisp at: ''wd-pos'' put: (Lisp at: ''wd-pos'') + (n quo: 2). ^o].
    n := self wdVarint.
    a := Lisp call: ''oop-alloc'' with: (Lisp at: ''cls-array'') with: self fmtPtr with: n.
    [i < n] whileTrue: [Lisp call: ''oop-at-put!'' with: a with: i with: (self wdBuild). i := i + 1].
    ^a
  ]
  SysRtWorld class >> wireTag: b c: c [
    <lisp: ''wire-tag!''>
    <arg: #c type: ''Oop''>
    | k |
    ((self isInt: c) or: [((self oopClass: c) ~= (Lisp at: ''cls-character'')) or: [(self isInt: (self oopAt: c i: 0)) not]]) ifTrue: [^0].
    k := self intVal: (self oopAt: c i: 0).
    (k < 0 or: [k > 127]) ifTrue: [^0].
    SysRtBase sbPutc: b c: k.
    ^1
  ]
  SysRtWorld class >> wirePrim: n argc: argc [
    <lisp: ''wire-prim!''>
    | k s s2 from |
    n = 284 ifTrue: [(Lisp at: ''wire-buf'') = 0 ifTrue: [Lisp at: ''wire-buf'' put: (SysRtBase sbNew)]. Memory at: (Lisp at: ''wire-buf'') + 8 put: 0. (argc = 2 and: [(self wireTag: (Lisp at: ''wire-buf'') c: (self arg: argc i: 2)) = 0]) ifTrue: [^0]. (self vmwWire: (Lisp at: ''wire-buf'') v: (self arg: argc i: 1) d: 0) = 0 ifTrue: [^0]. k := SysRtBase sbLen: (Lisp at: ''wire-buf''). Lisp call: ''gc-ensure!'' with: k + 64. s := Lisp call: ''oop-alloc'' with: (Lisp at: ''cls-string'') with: self fmtBytes with: k. SysRtBase memcpy: s + 24 src: (SysRtBase sbStr: (Lisp at: ''wire-buf'')) n: k. ^self primReturn: argc v: s].
    n = 285 ifTrue: [s2 := self arg: argc i: 1. from := argc = 2 ifTrue: [self arg: argc i: 2] ifFalse: [self stInt: 1]. ((self isInt: s2) or: [((self oopClass: s2) ~= (Lisp at: ''cls-string'')) or: [((self isInt: from) not) or: [((self intVal: from) < 1) or: [(self intVal: from) > ((self oopSize: s2) + 1)]]]]) ifTrue: [^0]. Lisp at: ''wd-base'' put: (((s2 + 23) + (self intVal: from)) as: ''Word''). Lisp at: ''wd-pos'' put: 0. Lisp at: ''wd-end'' put: (self oopSize: s2) - ((self intVal: from) - 1). Lisp at: ''wd-count'' put: 0. Lisp at: ''wd-bytes'' put: 0. Lisp at: ''wd-ok'' put: 1. ((self wdScan: 0) = 0 or: [(Lisp at: ''wd-pos'') < (Lisp at: ''wd-end'')]) ifTrue: [^0]. Lisp call: ''gc-ensure!'' with: (Lisp at: ''wd-bytes'') + 64. s2 := self arg: argc i: 1. from := argc = 2 ifTrue: [self arg: argc i: 2] ifFalse: [self stInt: 1]. Lisp at: ''wd-base'' put: (((s2 + 23) + (self intVal: from)) as: ''Word''). Lisp at: ''wd-pos'' put: 0. Lisp at: ''wd-ok'' put: 1. ^self primReturn: argc v: (self wdBuild)].
    ^(Lisp at: ''prim-unknown'')
  ]
  SysRtWorld class >> weakPrim: n argc: argc [
    <lisp: ''weak-prim!''>
    | i i2 s old |
    n = 286 ifTrue: [^self primReturn: argc v: (self stInt: (Lisp call: ''weak-new!'' with: (self arg: argc i: 1)))].
    n = 287 ifTrue: [i := self arg: argc i: 1. ((self isInt: i) and: [Lisp call: ''weak-valid?'' with: (self intVal: i)]) ifTrue: [^self primReturn: argc v: ((Lisp call: ''weak-get'' with: (self intVal: i)) as: ''Oop'')]. ^0].
    n = 288 ifTrue: [i2 := self arg: argc i: 1. ((self isInt: i2) and: [Lisp call: ''weak-valid?'' with: (self intVal: i2)]) ifTrue: [Lisp call: ''weak-free!'' with: (self intVal: i2). ^self primReturn: argc v: (Lisp at: ''st-nil'')]. ^0].
    n = 289 ifTrue: [s := self arg: argc i: 1. old := (Lisp at: ''weak-sem''). (self isImm: s) ifTrue: [^0]. Lisp at: ''weak-sem'' put: (s = (Lisp at: ''st-nil'') ifTrue: [0] ifFalse: [s]). ^self primReturn: argc v: (old ifTrue: [old] ifFalse: [(Lisp at: ''st-nil'')])].
    n = 290 ifTrue: [^self primReturn: argc v: (self stInt: (Lisp at: ''weak-cleared''))].
    ^(Lisp at: ''prim-unknown'')
  ]
  SysRtWorld class >> runPrim10: n argc: argc [
    <lisp: ''run-prim10!''>
    | r v |
    n = 280 ifTrue: [r := SysRtBase regionEnter. v := 0. v := self runPrim10In: n argc: argc. SysRtBase regionLeave: r. ^v].
    ^self runPrim10In: n argc: argc
  ]
  SysRtWorld class >> runPrim10In: n argc: argc [
    <lisp: ''run-prim10-in!''>
    | a b s k r op t o r2 id m id2 k2 s2 id3 detail id4 id5 bits k3 s3 id6 k4 b2 e m2 c o2 a2 z items args i bad x src r3 rcv m3 i2 k5 ok mx e2 |
    n caseOf: {[#(286 287 288 289 290)] -> [^self weakPrim: n argc: argc]. [#(292 293 294 295 296)] -> [^Lisp call: ''step-prim!'' with: n with: argc]. [291] -> [a := self arg: argc i: 1. b := self arg: argc i: 2. ((self isInt: a) not or: [(self isInt: b) not]) ifTrue: [^0]. s := SysRtBase sbNew. SysRtBase sbUint: s n: (self intVal: a). SysRtBase sbPutc: s c: 32. SysRtBase sbUint: s n: (self intVal: b). (Sys op: 84 p1: (SysRtBase sbStr: s) l1: (SysRtBase sbLen: s) p2: 0 l2: 0) < 0 ifTrue: [^self primReturn: argc v: (Lisp at: ''st-nil'')]. k := Sys op: 20 p1: 0 l1: 0 p2: 0 l2: 0. Lisp call: ''gc-ensure!'' with: k + 64. r := Lisp call: ''oop-alloc'' with: (Lisp at: ''cls-string'') with: self fmtBytes with: k. Sys op: 21 p1: r + 24 l1: k p2: 0 l2: 0. ^self primReturn: argc v: r]. [#(284 285)] -> [^self wirePrim: n argc: argc]. [300] -> [op := self arg: argc i: 1. t := self arg: argc i: 2. ((self isInt: op) and: [(self intVal: op) = 91]) ifTrue: [^self primReturn: argc v: (self stInt: (self vmwDigest))]. ((self isInt: op) and: [(self intVal: op) = 93]) ifTrue: [^self vmwSnapshotOp: argc]. ((self isInt: op) not or: [(((self intVal: op) = 86 or: [((self intVal: op) = 87) or: [(self intVal: op) = 92]]) not) or: [(self isVmwStr: t) not]]) ifTrue: [^0]. ^self primReturn: argc v: (self stInt: (Sys op: (self intVal: op) p1: t + 24 l1: (self oopSize: t) p2: 0 l2: 0))]. [272] -> [o := self arg: argc i: 1. (self isVmwStr: o) not ifTrue: [^0]. r2 := self vmwSpawn: (self arg: argc i: 1). ^self primReturn: argc v: (r2 < 0 ifTrue: [(Lisp at: ''st-nil'')] ifFalse: [self stInt: r2])]. [273] -> [id := self arg: argc i: 1. m := self arg: argc i: 2. ((self isInt: id) not or: [((self intVal: id) < 0) or: [(self isVmwStr: m) not]]) ifTrue: [^0]. ^self primReturn: argc v: (self stInt: (self vmwSysId: (Lisp at: ''vmw-op-send'') id: (self intVal: id) p: ((m + 24) as: ''Word'') l: (self oopSize: m)))]. [274] -> [id2 := self arg: argc i: 1. ((self isInt: id2) not or: [(self intVal: id2) < 0]) ifTrue: [^0]. k2 := self vmwSysId: (Lisp at: ''vmw-op-recv'') id: (self intVal: id2) p: 0 l: 0. k2 < 0 ifTrue: [^self primReturn: argc v: (self stInt: k2)]. Lisp call: ''gc-ensure!'' with: k2 + 64. s2 := Lisp call: ''oop-alloc'' with: (Lisp at: ''cls-string'') with: self fmtBytes with: k2. Sys op: (Lisp at: ''vmw-op-fetch'') p1: s2 + 24 l1: k2 p2: 0 l2: 0. ^self primReturn: argc v: s2]. [275] -> [id3 := self arg: argc i: 1. detail := argc = 2 ifTrue: [(self arg: argc i: 2) = (Lisp at: ''st-true'')] ifFalse: [0]. (self isInt: id3) not ifTrue: [^0]. ^self primReturn: argc v: (self stInt: (self vmwSysId: (Lisp at: ''vmw-op-state'') id: (self intVal: id3) p: (detail ifTrue: [''1''] ifFalse: [0]) l: (detail ifTrue: [1] ifFalse: [0])))]. [276] -> [id4 := self arg: argc i: 1. (self isInt: id4) not ifTrue: [^0]. ^self primReturn: argc v: (self stInt: (self vmwSysId: (Lisp at: ''vmw-op-kill'') id: (self intVal: id4) p: 0 l: 0))]. [277] -> [id5 := self arg: argc i: 1. (self isInt: id5) not ifTrue: [^0]. bits := self vmwSysId: (Lisp at: ''vmw-op-state'') id: (self intVal: id5) p: 0 l: 0. (bits < 0 or: [(bits bitAnd: 8) = 0]) ifTrue: [^self primReturn: argc v: (Lisp at: ''st-nil'')]. k3 := Sys op: (Lisp at: ''vmw-op-len'') p1: 0 l1: 0 p2: 0 l2: 0. Lisp call: ''gc-ensure!'' with: k3 + 64. s3 := Lisp call: ''oop-alloc'' with: (Lisp at: ''cls-string'') with: self fmtBytes with: k3. Sys op: (Lisp at: ''vmw-op-fetch'') p1: s3 + 24 l1: k3 p2: 0 l2: 0. ^self primReturn: argc v: s3]. [278] -> [id6 := self arg: argc i: 1. k4 := self arg: argc i: 2. ((self isInt: id6) not or: [k4 ~= (Lisp at: ''st-nil'') and: [((self isInt: k4) and: [(self intVal: k4) >= 0]) not]]) ifTrue: [^0]. b2 := SysRtBase sbNew. SysRtBase sbInt: b2 n: (self intVal: id6). SysRtBase sbPutc: b2 c: 32. k4 = (Lisp at: ''st-nil'') ifTrue: [SysRtBase sbPutc: b2 c: 45] ifFalse: [SysRtBase sbInt: b2 n: (self intVal: k4)]. ^self primReturn: argc v: (self stInt: (Sys op: (Lisp at: ''vmw-op-budget'') p1: (SysRtBase sbStr: b2) l1: (SysRtBase sbLen: b2) p2: 0 l2: 0))]. [279] -> [Lisp at: ''vmw-sealed'' put: 1. self freezeGlobals. ^self primReturn: argc v: (Lisp at: ''st-true'')]. [280] -> [^0]. [281] -> [^self primReturn: argc v: (self stInt: (Lisp at: ''heap-ptr''))]. [282] -> [c := self arg: argc i: 1. c = (self stInt: 5) ifTrue: [Sys trap: 5. ^0]. Sys trap: 4. ^0]. [283] -> [o2 := self arg: argc i: 1. a2 := self arg: argc i: 2. z := self arg: argc i: 3. ((self isVmwStr: o2) not or: [(self isInt: a2) or: [((self oopClass: a2) ~= (Lisp at: ''cls-array'')) or: [(self isInt: z) not]]]) ifTrue: [^0]. items := SysRtBase sbNew. args := SysRtBase sbNew. i := 0. bad := 0. SysRtBase sbInt: items n: (self intVal: z). [i < (self oopSize: a2)] whileTrue: [x := self oopAt: a2 i: i. ((self isVmwStr: x) and: [(self oopClass: x) = (Lisp at: ''cls-symbol'')]) ifTrue: [src := self kernelSource: (Lisp call: ''oop-cstr'' with: x). src ifTrue: [SysRtBase sbPutc: items c: 0. SysRtBase sbPuts: items s: (Lisp call: ''oop-cstr'' with: x). SysRtBase sbPutc: items c: 0. SysRtBase sbPuts: items s: src] ifFalse: [bad := 1]] ifFalse: [(self isVmwStr: x) ifTrue: [SysRtBase sbPutc: items c: 0. SysRtBase sbPutc: items c: 0. SysRtBase sbPutn: items p: x + 24 k: (self oopSize: x)] ifFalse: [bad := 1]]. i := i + 1]. SysRtBase sbPuts: args s: ''fresh ''. SysRtBase sbPutn: args p: o2 + 24 k: (self oopSize: o2). bad ifTrue: [^0]. r3 := Sys op: (Lisp at: ''vmw-op-spawn'') p1: (SysRtBase sbStr: args) l1: (SysRtBase sbLen: args) p2: (SysRtBase sbStr: items) l2: (SysRtBase sbLen: items). ^self primReturn: argc v: (r3 < 0 ifTrue: [(Lisp at: ''st-nil'')] ifFalse: [self stInt: r3])]. [297] -> [rcv := self arg: argc i: 0. m3 := self arg: argc i: 1. ((self isInt: rcv) or: [((self oopClass: rcv) ~= (Lisp at: ''cls-array'')) or: [(self isInt: m3) not]]) ifTrue: [^0]. i2 := 0. k5 := self oopSize: rcv. ok := 1. mx := self intVal: m3. [ok and: [i2 < k5]] whileTrue: [e2 := self oopAt: rcv i: i2. ((self isInt: e2) or: [((self oopClass: e2) ~= (Lisp at: ''cls-string'')) or: [(self oopSize: e2) > mx]]) ifTrue: [ok := 0]. i2 := i2 + 1]. ^self primReturn: argc v: (ok ifTrue: [(Lisp at: ''st-true'')] ifFalse: [(Lisp at: ''st-false'')])]} otherwise: [^(Lisp at: ''prim-unknown'')]
  ]
  SysRtWorld class >> isImm: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^o bitAnd: 3
  ]
  SysRtWorld class >> oopFmt: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(Memory at: o + 16) bitAnd: 3
  ]
  SysRtWorld class >> oopAt: o i: i [
    <inline>
    <arg: #o type: ''Oop''>
    <returns: ''Oop''>
    ^(Memory at: o + ((i + 3) * 8)) as: ''Oop''
  ]
  SysRtWorld class >> stBool: b [
    <inline>
    <returns: ''Oop''>
    ^b ifTrue: [Lisp at: ''st-true''] ifFalse: [Lisp at: ''st-false'']
  ]
  SysRtWorld class >> isPtr: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(o bitAnd: 3) not
  ]
  SysRtWorld class >> isInt: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^o bitAnd: 1
  ]
  SysRtWorld class >> oopByteAt: o i: i [
    <inline>
    <arg: #o type: ''Oop''>
    ^Memory u8At: (o + 24) + i
  ]
  SysRtWorld class >> ctxAtPut: o i: i v: v [
    <inline>
    <barrier>
    <arg: #o type: ''Oop''>
    <arg: #v type: ''Oop''>
    ^Memory at: o + ((i + 3) * 8) put: v
  ]
  SysRtWorld class >> max: a b: b [
    <inline>
    ^a > b ifTrue: [a] ifFalse: [b]
  ]
  SysRtWorld class >> intVal: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^o >> 1
  ]
  SysRtWorld class >> arg: argc i: i [
    <inline>
    <returns: ''Oop''>
    ^self oopAt: (Lisp at: ''ip-ctx'') i: (self argSlot: argc i: i)
  ]
  SysRtWorld class >> argSlot: argc i: i [
    <inline>
    ^(Lisp at: ''ip-sp'') - ((argc - i) + 1)
  ]
  SysRtWorld class >> push: v [
    <arg: #v type: ''Oop''>
    self ctxAtPut: (Lisp at: ''ip-ctx'') i: (Lisp at: ''ip-sp'') v: v.
    Lisp at: ''ip-sp'' put: (Lisp at: ''ip-sp'') + 1
  ]
  SysRtWorld class >> oopSize: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(Memory at: o + 16) >> 8
  ]
  SysRtWorld class >> min: a b: b [
    <inline>
    ^a < b ifTrue: [a] ifFalse: [b]
  ]
  SysRtWorld class >> isFloat: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(o bitAnd: 7) = 2
  ]
  SysRtWorld class >> oopClass: o [
    <inline>
    <arg: #o type: ''Oop''>
    <returns: ''Oop''>
    ^(o bitAnd: 3) = 0 ifTrue: [(Memory at: o) as: ''Oop''] ifFalse: [(o bitAnd: 1) = 1 ifTrue: [Lisp at: ''cls-smallint''] ifFalse: [Lisp at: ''cls-smallfloat'']]
  ]
  SysRtWorld class >> oopByteAtPut: o i: i v: v [
    <inline>
    <arg: #o type: ''Oop''>
    ^Memory u8At: (o + 24) + i put: v
  ]
  SysRtWorld class >> stInt: n [
    <inline>
    <returns: ''Oop''>
    ^((n << 1) bitOr: 1) as: ''Oop''
  ]
  SysRtWorld class >> primReturn: argc v: v [
    <inline>
    <arg: #v type: ''Oop''>
    Lisp at: ''ip-sp'' put: (Lisp at: ''ip-sp'') - (argc + 1).
    self push: v.
    ^1
  ]
  SysRtWorld class >> bootOpItem [ <constant> ^60 ]
  SysRtWorld class >> fmtBytes [ <constant> ^1 ]
  SysRtWorld class >> mSource [ <constant> ^8 ]
  SysRtWorld class >> bootOpFetch [ <constant> ^21 ]
  SysRtWorld class >> fmtPtr [ <constant> ^0 ]
  SysRtWorld class >> vmwServeRaw [
    <lisp: ''vmw-serve-raw!''>
    | n req k text |
    Sys op: self vmwOpWatch p1: 0 l1: 0 p2: 0 l2: 0.
    Sys handler: #vmwOnMsg: at: 19.
    [1] whileTrue: [n := self vmwSysId: (Lisp at: ''vmw-op-recv'') id: 0 p: 0 l: 0. n < 0 ifTrue: [Sys idleQuiet: -1] ifFalse: [req := SysRtBase xmalloc: n + 1. Sys op: (Lisp at: ''vmw-op-fetch'') p1: req l1: n p2: 0 l2: 0. Memory u8At: req + n put: 0. Memory at: (Lisp at: ''vmw-out'') + 8 put: 0. k := Memory u8At: req + 0. text := req + 1. k = 101 ifTrue: [self vmwEval: text] ifFalse: [k = 111 ifTrue: [self vmwEvalObject: text] ifFalse: [k = 108 ifTrue: [(Lisp at: ''vmw-sealed'') ifTrue: [self vmwSendError: ''conteneur scellé : chargement refusé''] ifFalse: [self vmwLoad: text]] ifFalse: [k = 115 ifTrue: [Lisp at: ''vmw-sealed'' put: 1. self vmwSendOk: (Lisp at: ''st-true'') ps: (Lisp at: ''st-nil'')] ifFalse: [k = 113 ifTrue: [Lisp at: ''vmw-lisp-mark'' put: (Lisp at: ''heap-ptr''). Lisp at: ''vmw-lisp-quota'' put: (self atoiDec: text). self vmwSendOk: (Lisp at: ''st-true'') ps: (Lisp at: ''st-nil'')] ifFalse: [self vmwSendError: ''demande invalide'']]]]]. 0]]
  ]
  SysRtWorld class >> vmwOpWatch [ <constant> ^82 ]

  SysRtWorld class >> bootInt: s k: k [
    <lisp: ''boot-int''>
    | i n v neg in r done c |
    i := 0.
    n := 0.
    v := 0.
    neg := 0.
    in := 0.
    r := 0.
    done := 0.
    [done not and: [(Memory u8At: s + i) ~= 0]] whileTrue: [c := Memory u8At: s + i. (c = 32 or: [(c = 9) or: [c = 10]]) ifTrue: [in ifTrue: [n = k ifTrue: [r := neg ifTrue: [0 - v] ifFalse: [v]. done := 1]. n := n + 1. in := 0. v := 0. neg := 0]] ifFalse: [in := 1. c = 45 ifTrue: [neg := 1] ifFalse: [v := (v * 10) + (c - 48)]]. i := i + 1].
    (done not and: [(in) and: [n = k]]) ifTrue: [r := neg ifTrue: [0 - v] ifFalse: [v]].
    ^r
  ]
  SysRtWorld class >> bootItem: n [
    <lisp: ''boot-item''>
    | b len buf |
    (Lisp at: ''vmw-fresh-checked'') = 0 ifTrue: [Lisp at: ''vmw-fresh-checked'' put: 1. (Sys op: self vmwOpFresh p1: 0 l1: 0 p2: 0 l2: 0) = 1 ifTrue: [Lisp call: ''vmw-fresh-main!'']].
    b := SysRtBase sbNew.
    SysRtBase sbInt: b n: n.
    len := Sys op: self bootOpItem p1: (SysRtBase sbStr: b) l1: (SysRtBase sbLen: b) p2: 0 l2: 0.
    len < 0 ifTrue: [^0].
    buf := SysRtBase xmalloc: len + 1.
    Sys op: self bootOpFetch p1: buf l1: len p2: 0 l2: 0.
    Memory u8At: buf + len put: 0.
    ^buf
  ]
  SysRtWorld class >> vmwOpFresh [ <constant> ^83 ]

  SysRtWorld class >> stLoadBySmalltalk: src [
    <lisp: ''st-load-by-smalltalk!''>
    | r |
    (Lisp call: ''global-find'' with: ''StLoader'') = 0 ifTrue: [Lisp call: ''load-error!'' with: 0 with: ''no Smalltalk compiler in this kernel: the file cannot be compiled''. ^0].
    r := Lisp call: ''st-send1'' with: (self oopAt: (Lisp call: ''global-find'' with: ''StLoader'') i: 1) with: (Lisp call: ''st-symbol'' with: ''load:'') with: (Lisp call: ''st-string'' with: src).
    ((Lisp at: ''st-quit'') or: [r = (Lisp at: ''st-true'') and: [(Lisp at: ''st-abort'') = 0]]) ifTrue: [^1].
    ^0
  ]
  "charge un texte source par le compilateur Smalltalk (StLoader class>>load:) ; 1 si tout s''est bien
   passé. Le Lisp passe aussi, avant le choix du compilateur (st-compiler), par le compilateur écrit en
   Lisp : le runtime sur ses objets ne s''en sert plus (étape 10h-3)"
  SysRtWorld class >> stLoad: src [
    <lisp: ''st-load!''>
    ^self stLoadBySmalltalk: src
  ]

]' ]
  "46-sched.lisp, 49-irq.lisp et 59-step.lisp : processus, ordonnanceur, sémaphores, appels système, interruptions, pas à pas ; étape 8 (#308) ; tables de primitives et gestionnaires (st-retune!, run-prim3!, run-prim6!, prim-dispatch-init!, run-prim-group!, run-prim-dispatch!) ajoutés à l'étape 10c (#310) ; stepping? et step-prim! (invariant inv-no-stepping) à l'étape 10d"
  SysRuntime class >> schedSource [ ^'SysModule subclass: SysRtSched [
  SysRtSched class >> procState: p [
    <lisp: ''proc-state''>
    <arg: #p type: ''Oop''>
    ^self intVal: (self oopAt: p i: 2)
  ]
  SysRtSched class >> procPrio: p [
    <lisp: ''proc-prio''>
    <arg: #p type: ''Oop''>
    ^self intVal: (self oopAt: p i: 1)
  ]
  SysRtSched class >> readyAdd: p [
    <lisp: ''ready-add!''>
    <arg: #p type: ''Oop''>
    | n j |
    ((Lisp at: ''st-ready'') = 0 or: [(Lisp at: ''st-ready-n'') >= (self oopSize: (Lisp at: ''st-ready''))]) ifTrue: [n := Lisp call: ''array-new'' with: ((Lisp at: ''st-ready'') = 0 ifTrue: [64] ifFalse: [2 * (self oopSize: (Lisp at: ''st-ready''))]). j := 0. [j < (Lisp at: ''st-ready-n'')] whileTrue: [Lisp call: ''oop-at-put!'' with: n with: j with: (self oopAt: (Lisp at: ''st-ready'') i: j). j := j + 1]. Lisp at: ''st-ready'' put: n].
    Lisp call: ''oop-at-put!'' with: (Lisp at: ''st-ready'') with: (Lisp at: ''st-ready-n'') with: p.
    Lisp at: ''st-ready-n'' put: (Lisp at: ''st-ready-n'') + 1
  ]
  SysRtSched class >> readyRemove: p [
    <lisp: ''ready-remove!''>
    <arg: #p type: ''Oop''>
    | i |
    i := 0.
    [i < (Lisp at: ''st-ready-n'')] whileTrue: [(self oopAt: (Lisp at: ''st-ready'') i: i) = p ifTrue: [Lisp at: ''st-ready-n'' put: (Lisp at: ''st-ready-n'') - 1. Lisp call: ''oop-at-put!'' with: (Lisp at: ''st-ready'') with: i with: (self oopAt: (Lisp at: ''st-ready'') i: (Lisp at: ''st-ready-n'')). Lisp call: ''oop-at-put!'' with: (Lisp at: ''st-ready'') with: (Lisp at: ''st-ready-n'') with: (Lisp at: ''st-nil''). i := (Lisp at: ''st-ready-n'')] ifFalse: [i := i + 1]]
  ]
  SysRtSched class >> procSetState: p s: s [
    <lisp: ''proc-set-state!''>
    <arg: #p type: ''Oop''>
    | v old |
    (s = 3 or: [s = 4]) ifTrue: [self allocReset: p].
    v := self oopAt: p i: 2.
    old := (self isInt: v) ifTrue: [self intVal: v] ifFalse: [0].
    (old = 1 and: [s ~= 1]) ifTrue: [self readyRemove: p].
    (old ~= 1 and: [s = 1]) ifTrue: [self readyAdd: p].
    ^Lisp call: ''oop-at-put!'' with: p with: 2 with: (self stInt: s)
  ]
  SysRtSched class >> procReady: p [
    <lisp: ''proc-ready!''>
    <arg: #p type: ''Oop''>
    Lisp at: ''proc-seq'' put: (Lisp at: ''proc-seq'') + 1.
    Lisp call: ''oop-at-put!'' with: p with: 4 with: (self stInt: (Lisp at: ''proc-seq'')).
    ^self procSetState: p s: 1
  ]
  SysRtSched class >> procReadyFront: p [
    <lisp: ''proc-ready-front!''>
    <arg: #p type: ''Oop''>
    Lisp at: ''proc-front'' put: (Lisp at: ''proc-front'') - 1.
    Lisp call: ''oop-at-put!'' with: p with: 4 with: (self stInt: (Lisp at: ''proc-front'')).
    ^self procSetState: p s: 1
  ]
  SysRtSched class >> isProcMain [
    <lisp: ''proc-main?''>
    ^(Lisp at: ''ip-proc'') = 0 or: [(self oopAt: (Lisp at: ''ip-proc'') i: 6) = (self stInt: 1)]
  ]
  SysRtSched class >> curPrio [
    <lisp: ''cur-prio''>
    (Lisp at: ''ip-proc'') = 0 ifTrue: [^(Lisp at: ''default-priority'')].
    ^self procPrio: (Lisp at: ''ip-proc'')
  ]
  SysRtSched class >> procsAdd: p [
    <lisp: ''procs-add!''>
    <arg: #p type: ''Oop''>
    | i placed n j |
    i := 0.
    placed := 0.
    [placed not and: [i < (self oopSize: (Lisp at: ''st-procs''))]] whileTrue: [(self oopAt: (Lisp at: ''st-procs'') i: i) = (Lisp at: ''st-nil'') ifTrue: [Lisp call: ''oop-at-put!'' with: (Lisp at: ''st-procs'') with: i with: p. placed := 1]. i := i + 1].
    placed not ifTrue: [n := Lisp call: ''array-new'' with: 2 * (self oopSize: (Lisp at: ''st-procs'')). j := 0. [j < (self oopSize: (Lisp at: ''st-procs''))] whileTrue: [Lisp call: ''oop-at-put!'' with: n with: j with: (self oopAt: (Lisp at: ''st-procs'') i: j). j := j + 1]. Lisp call: ''oop-at-put!'' with: n with: (self oopSize: (Lisp at: ''st-procs'')) with: p. Lisp at: ''st-procs'' put: n. ^0].
    ^0
  ]
  SysRtSched class >> procsRemove: p [
    <lisp: ''procs-remove!''>
    <arg: #p type: ''Oop''>
    | i |
    i := 0.
    [i < (self oopSize: (Lisp at: ''st-procs''))] whileTrue: [(self oopAt: (Lisp at: ''st-procs'') i: i) = p ifTrue: [Lisp call: ''oop-at-put!'' with: (Lisp at: ''st-procs'') with: i with: (Lisp at: ''st-nil'')]. i := i + 1]
  ]
  SysRtSched class >> schedEnsureMain [
    <lisp: ''sched-ensure-main!''>
    | pc p |
    (Lisp at: ''ip-proc'') = 0 ifTrue: [pc := Lisp call: ''find-class'' with: ''Process''. pc = 0 ifTrue: [^0]. (Lisp at: ''st-procs'') = 0 ifTrue: [Lisp at: ''st-procs'' put: (Lisp call: ''array-new'' with: 64)]. p := Lisp call: ''new-instance'' with: pc. Lisp call: ''oop-at-put!'' with: p with: 1 with: (self stInt: (Lisp at: ''default-priority'')). Lisp call: ''oop-at-put!'' with: p with: 2 with: (self stInt: 2). Lisp call: ''oop-at-put!'' with: p with: 4 with: (self stInt: 0). Lisp call: ''oop-at-put!'' with: p with: 6 with: (self stInt: 1). (Lisp at: ''st-sys-early'') ~= 0 ifTrue: [Lisp call: ''oop-at-put!'' with: p with: 9 with: (Lisp at: ''st-sys-early'')]. Lisp at: ''st-sys-early'' put: 0. self procsAdd: p. Lisp at: ''alloc-mark'' put: (Lisp call: ''alloc-total''). Lisp at: ''ip-proc'' put: p. Lisp call: ''proc-note-vat!''. ^1].
    ^1
  ]
  SysRtSched class >> schedPick [
    <lisp: ''sched-pick''>
    <var: #best type: ''Oop''>
    <returns: ''Oop''>
    | best i p |
    best := (0) as: ''Oop''.
    i := 0.
    [i < (Lisp at: ''st-ready-n'')] whileTrue: [p := self oopAt: (Lisp at: ''st-ready'') i: i. (p ~= (Lisp at: ''st-nil'') and: [(self procState: p) = 1]) ifTrue: [(best = 0 or: [((self procPrio: p) > (self procPrio: best)) or: [(self procPrio: p) = (self procPrio: best) and: [(self intVal: (self oopAt: p i: 4)) < (self intVal: (self oopAt: best i: 4))]]]) ifTrue: [best := p]]. i := i + 1].
    ^best
  ]
  SysRtSched class >> schedSwitch: p [
    <lisp: ''sched-switch!''>
    <arg: #p type: ''Oop''>
    p ~= (Lisp at: ''ip-proc'') ifTrue: [p ~= (Lisp at: ''st-idle-proc'') ifTrue: [Lisp at: ''st-idle-gc-done'' put: 0]. Lisp call: ''ctx-save!''. self allocAttribute. Lisp call: ''oop-at-put!'' with: (Lisp at: ''ip-proc'') with: 0 with: (Lisp at: ''ip-ctx''). Lisp call: ''ctx-escape-chain!'' with: (Lisp at: ''ip-ctx''). Lisp call: ''oop-at-put!'' with: (Lisp at: ''ip-proc'') with: 7 with: (self stInt: (Lisp at: ''st-irq-mask'')). Lisp at: ''ip-proc'' put: p. Lisp call: ''proc-note-vat!''. self allocCheck. Lisp call: ''ctx-load!'' with: (self oopAt: p i: 0). (self oopAt: p i: 7) = (self stInt: 1) ifTrue: [Lisp at: ''st-irq-mask'' put: 1] ifFalse: [self stIrqUnmask]].
    ^self procSetState: p s: 2
  ]
  SysRtSched class >> stSysResult [
    <lisp: ''st-sys-result''>
    <returns: ''Oop''>
    (Lisp at: ''ip-proc'') ~= 0 ifTrue: [^self oopAt: (Lisp at: ''ip-proc'') i: 9].
    (Lisp at: ''st-sys-early'') = 0 ifTrue: [^(Lisp at: ''st-nil'')].
    ^(Lisp at: ''st-sys-early'')
  ]
  SysRtSched class >> stSysResult: s [
    <lisp: ''st-sys-result!''>
    <arg: #s type: ''Oop''>
    (Lisp at: ''ip-proc'') = 0 ifTrue: [Lisp at: ''st-sys-early'' put: s. ^0].
    ^Lisp call: ''oop-at-put!'' with: (Lisp at: ''ip-proc'') with: 9 with: s
  ]
  SysRtSched class >> stSysCapture [
    <lisp: ''st-sys-capture!''>
    | len s |
    len := Sys op: 20 p1: 0 l1: 0 p2: 0 l2: 0.
    len = 0 ifTrue: [^self stSysResult: (Lisp at: ''st-nil'')].
    Lisp call: ''gc-ensure!'' with: 32 + len.
    s := Lisp call: ''oop-alloc'' with: (Lisp at: ''cls-string'') with: self fmtBytes with: len.
    Sys op: 21 p1: s + 24 l1: len p2: 0 l2: 0.
    ^self stSysResult: s
  ]
  SysRtSched class >> isStrOrNil: o [
    <lisp: ''str-or-nil?''>
    <arg: #o type: ''Oop''>
    ^o = (Lisp at: ''st-nil'') or: [Lisp call: ''bytes-obj?'' with: o]
  ]
  SysRtSched class >> isStSysArgsOk: argc k: k [
    <lisp: ''st-sys-args-ok?''>
    ^(self isInt: (self arg: argc i: 1)) and: [((self intVal: (self arg: argc i: 1)) ~= 89) and: [(self isStrOrNil: (self arg: argc i: 2)) and: [self isStrOrNil: (self arg: argc i: 3)]]]
  ]
  SysRtSched class >> sysPtr: o [
    <lisp: ''sys-ptr''>
    <arg: #o type: ''Oop''>
    <returns: ''Oop''>
    o = (Lisp at: ''st-nil'') ifTrue: [^(0) as: ''Oop''].
    ^o + 24
  ]
  SysRtSched class >> sysLen: o [
    <lisp: ''sys-len''>
    <arg: #o type: ''Oop''>
    o = (Lisp at: ''st-nil'') ifTrue: [^0].
    ^self oopSize: o
  ]
  SysRtSched class >> stSysPrim: argc dir: dir [
    <lisp: ''st-sys-prim!''>
    <arg: #dir type: ''Oop''>
    | op a b st |
    dir ifTrue: [Sys op: 36 p1: (self sysPtr: dir) l1: (self sysLen: dir) p2: 0 l2: 0].
    op := self arg: argc i: 1.
    a := self arg: argc i: 2.
    b := self arg: argc i: 3.
    st := Sys op: (self intVal: op) p1: (self sysPtr: a) l1: (self sysLen: a) p2: (self sysPtr: b) l2: (self sysLen: b).
    self stSysCapture.
    ^self primReturn: argc v: (self stInt: st)
  ]
  SysRtSched class >> normalizePath: argc [
    <lisp: ''normalize-path!''>
    <returns: ''Oop''>
    | len p i o start l k s |
    len := self oopSize: (self arg: argc i: 0).
    Lisp call: ''gc-ensure!'' with: len + 64.
    (Lisp at: ''path-buf-cap'') < len ifTrue: [Lisp at: ''path-buf'' put: (SysRtBase malloc: len + 64). Lisp at: ''path-buf-cap'' put: len + 64].
    p := self arg: argc i: 0.
    i := 0.
    o := 0.
    [i < len] whileTrue: [[i < len and: [(self oopByteAt: p i: i) = 47]] whileTrue: [i := i + 1]. start := i. [i < len and: [(self oopByteAt: p i: i) ~= 47]] whileTrue: [i := i + 1]. l := i - start. l = 0 ifTrue: [0] ifFalse: [(l = 1 and: [(self oopByteAt: p i: start) = 46]) ifTrue: [0] ifFalse: [(l = 2 and: [((self oopByteAt: p i: start) = 46) and: [(self oopByteAt: p i: start + 1) = 46]]) ifTrue: [[o > 0 and: [(Memory u8At: (Lisp at: ''path-buf'') + (o - 1)) ~= 47]] whileTrue: [o := o - 1]. o > 0 ifTrue: [o := o - 1]] ifFalse: [Memory u8At: (Lisp at: ''path-buf'') + o put: 47. o := o + 1. k := 0. [k < l] whileTrue: [Memory u8At: (Lisp at: ''path-buf'') + (o + k) put: (self oopByteAt: p i: start + k). k := k + 1]. o := o + l]]]].
    o = 0 ifTrue: [Memory u8At: (Lisp at: ''path-buf'') + 0 put: 47. o := 1].
    s := Lisp call: ''oop-alloc'' with: (Lisp at: ''cls-string'') with: self fmtBytes with: o.
    SysRtBase memcpy: s + 24 src: (Lisp at: ''path-buf'') n: o.
    ^s
  ]
  SysRtSched class >> stInjectTrampoline [
    <lisp: ''st-inject-trampoline!''>
    | a |
    (Lisp at: ''st-inject-method'') = 0 ifTrue: [a := Lisp call: ''asm-new'' with: 1 with: 0. Lisp call: ''asm-op!'' with: a with: self opPushTemp with: 0 with: 0. Lisp call: ''asm-op!'' with: a with: self opSend with: (Lisp call: ''asm-lit!'' with: a with: (Lisp call: ''st-symbol'' with: ''value'')) with: 0. Lisp call: ''asm-op!'' with: a with: self opPop with: 0 with: 0. Lisp call: ''asm-op!'' with: a with: self opDiscardReturn with: 0 with: 0. Lisp at: ''st-inject-method'' put: (Lisp call: ''asm-finish!'' with: a with: (Lisp call: ''st-symbol'' with: ''injected'') with: (Lisp at: ''cls-object'')). ^0].
    ^0
  ]
  SysRtSched class >> schedIdleProc [
    <lisp: ''sched-idle-proc!''>
    <returns: ''Oop''>
    | g a m p |
    g := Lisp call: ''global-find'' with: ''Processor''.
    ((Lisp call: ''find-class'' with: ''Process'') = 0 or: [g = 0]) ifTrue: [^(0) as: ''Oop''].
    Lisp call: ''gc-ensure!'' with: 4096.
    a := Lisp call: ''asm-new'' with: 0 with: 0.
    Lisp call: ''asm-op!'' with: a with: self opPushSelf with: 0 with: 0.
    Lisp call: ''asm-op!'' with: a with: self opSend with: (Lisp call: ''asm-lit!'' with: a with: (Lisp call: ''st-symbol'' with: ''primIdle'')) with: 0.
    Lisp call: ''asm-op!'' with: a with: self opPop with: 0 with: 0.
    Lisp call: ''asm-op!'' with: a with: self opJump with: 0 with: 0.
    m := Lisp call: ''asm-finish!'' with: a with: (Lisp call: ''st-symbol'' with: ''idle'') with: (Lisp at: ''cls-object'').
    p := Lisp call: ''new-instance'' with: (Lisp call: ''find-class'' with: ''Process'').
    Lisp call: ''oop-at-put!'' with: p with: 0 with: (Lisp call: ''new-context'' with: m with: (self oopAt: (Lisp call: ''global-find'' with: ''Processor'') i: 1) with: (Lisp at: ''st-nil'') with: (Lisp at: ''st-nil'')).
    Lisp call: ''oop-at-put!'' with: p with: 1 with: (self stInt: 0).
    Lisp call: ''oop-at-put!'' with: p with: 3 with: (Lisp call: ''st-string'' with: ''idle'').
    Lisp call: ''oop-at-put!'' with: p with: 6 with: (self stInt: 0).
    self procReady: p.
    self procsAdd: p.
    Lisp at: ''st-idle-proc'' put: p.
    ^p
  ]
  SysRtSched class >> schedReschedule [
    <lisp: ''sched-reschedule!''>
    <var: #p type: ''Oop''>
    | p |
    p := self schedPick.
    (p = 0 and: [(Lisp at: ''st-idle-proc'') = 0 or: [(self procState: (Lisp at: ''st-idle-proc'')) = 5]]) ifTrue: [p := self schedIdleProc].
    p = 0 ifTrue: [^Lisp call: ''st-fail!'' with: ''deadlock: no runnable process''].
    ^self schedSwitch: p
  ]
  SysRtSched class >> schedTimeslice [
    <lisp: ''sched-timeslice!''>
    <var: #p type: ''Oop''>
    | p |
    (Lisp at: ''ip-proc'') ~= 0 ifTrue: [p := self schedPick. (p ~= 0 and: [(self procPrio: p) >= (self curPrio)]) ifTrue: [self procReady: (Lisp at: ''ip-proc''). ^self schedSwitch: p]. ^0].
    ^0
  ]
  SysRtSched class >> stCheckDeadline [
    <lisp: ''st-check-deadline!''>
    ((Lisp at: ''st-next-deadline'') and: [(Sys clock) >= (Lisp at: ''st-next-deadline'')]) ifTrue: [Lisp at: ''st-next-deadline'' put: 0. Sys raise: self timerVector. ^Lisp call: ''st-retune!''].
    ^0
  ]
  SysRtSched class >> stInputWake [
    <lisp: ''st-input-wake!''>
    (Lisp at: ''st-input-sem'') ifTrue: [self semSignal: (Lisp at: ''st-input-sem''). Lisp at: ''st-input-sem'' put: 0. ^Lisp call: ''st-retune!''].
    ^0
  ]
  SysRtSched class >> stOnTick: n [
    <lisp: ''st-on-tick''>
    (Lisp at: ''prof-on'') ifTrue: [Lisp call: ''prof-sample!''].
    self stCheckDeadline.
    ((Lisp at: ''st-input-sem'') and: [Sys inputReady]) ifTrue: [self stInputWake. (Lisp at: ''st-irq-mask'') not ifTrue: [self schedPreempt]].
    (Lisp at: ''st-quantum'') > 0 ifTrue: [Lisp at: ''st-slice-used'' put: (Lisp at: ''st-slice-used'') + (Lisp at: ''st-tick-period''). (Lisp at: ''st-slice-used'') >= (Lisp at: ''st-quantum'') ifTrue: [Lisp at: ''st-slice-used'' put: 0. Lisp at: ''st-slice-due'' put: 1]].
    (Lisp at: ''st-slice-due'') ifTrue: [(Lisp at: ''st-irq-mask'') ifTrue: [Lisp at: ''st-irq-pending'' put: ((Lisp at: ''st-irq-pending'') bitOr: (1 << n)). ^0]. Lisp at: ''st-slice-due'' put: 0. ^self schedTimeslice].
    ^0
  ]
  SysRtSched class >> schedPreempt [
    <lisp: ''sched-preempt!''>
    <var: #p type: ''Oop''>
    | p |
    (Lisp at: ''st-irq-mask'') ifTrue: [Lisp at: ''st-preempt-due'' put: 1. ^0].
    p := self schedPick.
    (p ~= 0 and: [(self procPrio: p) > (self curPrio)]) ifTrue: [self procReadyFront: (Lisp at: ''ip-proc''). ^self schedSwitch: p].
    ^0
  ]
  SysRtSched class >> procFinishCurrent [
    <lisp: ''proc-finish-current!''>
    self procSetState: (Lisp at: ''ip-proc'') s: 5.
    self procsRemove: (Lisp at: ''ip-proc'').
    ^self schedReschedule
  ]
  SysRtSched class >> allocAttribute [
    <lisp: ''alloc-attribute!''>
    | now d a |
    now := Lisp call: ''alloc-total''.
    ((Lisp at: ''ip-proc'') ~= 0 and: [(self oopSize: (Lisp at: ''ip-proc'')) > (Lisp at: ''proc-budget'')]) ifTrue: [d := now - (Lisp at: ''alloc-mark''). a := self oopAt: (Lisp at: ''ip-proc'') i: (Lisp at: ''proc-alloc''). d > 0 ifTrue: [Lisp call: ''oop-at-put!'' with: (Lisp at: ''ip-proc'') with: (Lisp at: ''proc-alloc'') with: (self stInt: ((self isInt: a) ifTrue: [self intVal: a] ifFalse: [0]) + d)]].
    Lisp at: ''alloc-mark'' put: now
  ]
  SysRtSched class >> allocCheck [
    <lisp: ''alloc-check!''>
    | a |
    ((Lisp at: ''ip-proc'') ~= 0 and: [((self oopSize: (Lisp at: ''ip-proc'')) > (Lisp at: ''proc-budget'')) and: [self isInt: (self oopAt: (Lisp at: ''ip-proc'') i: (Lisp at: ''proc-budget''))]]) ifTrue: [a := self oopAt: (Lisp at: ''ip-proc'') i: (Lisp at: ''proc-alloc''). ((self isInt: a) and: [(self intVal: a) > (self intVal: (self oopAt: (Lisp at: ''ip-proc'') i: (Lisp at: ''proc-budget'')))]) ifTrue: [Lisp call: ''oop-at-put!'' with: (Lisp at: ''ip-proc'') with: (Lisp at: ''proc-alloc'') with: (self stInt: 0). ^Sys raise: (Lisp at: ''quota-vector'')]. ^0].
    ^0
  ]
  SysRtSched class >> isAllocOver: bytes [
    <lisp: ''alloc-over?''>
    | a |
    ((Lisp at: ''budgets-on'') and: [((Lisp at: ''ip-proc'') ~= 0) and: [((self oopSize: (Lisp at: ''ip-proc'')) > (Lisp at: ''proc-budget'')) and: [self isInt: (self oopAt: (Lisp at: ''ip-proc'') i: (Lisp at: ''proc-budget''))]]]) ifTrue: [self allocAttribute. a := self oopAt: (Lisp at: ''ip-proc'') i: (Lisp at: ''proc-alloc''). ^(((self isInt: a) ifTrue: [self intVal: a] ifFalse: [0]) + bytes) > (self intVal: (self oopAt: (Lisp at: ''ip-proc'') i: (Lisp at: ''proc-budget'')))].
    ^0
  ]
  SysRtSched class >> allocReset: p [
    <lisp: ''alloc-reset!''>
    <arg: #p type: ''Oop''>
    (p ~= 0 and: [(self oopSize: p) > (Lisp at: ''proc-budget'')]) ifTrue: [p = (Lisp at: ''ip-proc'') ifTrue: [self allocAttribute]. ^Lisp call: ''oop-at-put!'' with: p with: (Lisp at: ''proc-alloc'') with: (self stInt: 0)].
    ^0
  ]
  SysRtSched class >> procVatOfActive [
    <lisp: ''proc-vat-of-active''>
    <returns: ''Oop''>
    ((Lisp at: ''ip-proc'') ~= 0 and: [(self oopSize: (Lisp at: ''ip-proc'')) > (Lisp at: ''proc-vat'')]) ifTrue: [^self oopAt: (Lisp at: ''ip-proc'') i: (Lisp at: ''proc-vat'')].
    ^(Lisp at: ''st-nil'')
  ]
  SysRtSched class >> isProcObj: o [
    <lisp: ''proc-obj?''>
    <arg: #o type: ''Oop''>
    ^(self isPtr: o) and: [(self oopClass: o) = (Lisp call: ''find-class'' with: ''Process'')]
  ]
  SysRtSched class >> schedWaiter: sem [
    <lisp: ''sched-waiter''>
    <var: #best type: ''Oop''>
    <returns: ''Oop''>
    <arg: #sem type: ''Oop''>
    | best i p |
    best := (0) as: ''Oop''.
    i := 0.
    [i < (self oopSize: (Lisp at: ''st-procs''))] whileTrue: [p := self oopAt: (Lisp at: ''st-procs'') i: i. (p ~= (Lisp at: ''st-nil'') and: [((self procState: p) = 3) and: [(self oopAt: p i: 5) = sem]]) ifTrue: [(best = 0 or: [((self procPrio: p) > (self procPrio: best)) or: [(self procPrio: p) = (self procPrio: best) and: [(self intVal: (self oopAt: p i: 4)) < (self intVal: (self oopAt: best i: 4))]]]) ifTrue: [best := p]]. i := i + 1].
    ^best
  ]
  SysRtSched class >> semSignals: s [
    <lisp: ''sem-signals''>
    <arg: #s type: ''Oop''>
    (self isInt: (self oopAt: s i: 0)) ifTrue: [^self intVal: (self oopAt: s i: 0)].
    ^0
  ]
  SysRtSched class >> semSignal: s [
    <lisp: ''sem-signal!''>
    <arg: #s type: ''Oop''>
    <var: #w type: ''Oop''>
    | w |
    w := self schedWaiter: s.
    w = 0 ifTrue: [^Lisp call: ''oop-at-put!'' with: s with: 0 with: (self stInt: (self semSignals: s) + 1)].
    Lisp call: ''oop-at-put!'' with: w with: 5 with: (Lisp at: ''st-nil'').
    ^self procReady: w
  ]
  SysRtSched class >> schedMainProc [
    <lisp: ''sched-main-proc''>
    <var: #m type: ''Oop''>
    <returns: ''Oop''>
    | m i p |
    m := (0) as: ''Oop''.
    i := 0.
    (Lisp at: ''st-procs'') ifTrue: [[i < (self oopSize: (Lisp at: ''st-procs''))] whileTrue: [p := self oopAt: (Lisp at: ''st-procs'') i: i. (p ~= (Lisp at: ''st-nil'') and: [(self oopAt: p i: 6) = (self stInt: 1)]) ifTrue: [m := p]. i := i + 1]].
    ^m
  ]
  SysRtSched class >> schedResetMain [
    <lisp: ''sched-reset-main!''>
    <var: #m type: ''Oop''>
    | m |
    ((Lisp at: ''ip-proc'') ~= 0 and: [(self isProcMain) not]) ifTrue: [m := self schedMainProc. m ~= 0 ifTrue: [Lisp call: ''ctx-save!''. Lisp call: ''oop-at-put!'' with: (Lisp at: ''ip-proc'') with: 0 with: (Lisp at: ''ip-ctx''). Lisp call: ''ctx-escape-chain!'' with: (Lisp at: ''ip-ctx''). Lisp call: ''oop-at-put!'' with: (Lisp at: ''ip-proc'') with: 7 with: (self stInt: (Lisp at: ''st-irq-mask'')). self procReady: (Lisp at: ''ip-proc''). Lisp call: ''oop-at-put!'' with: m with: 5 with: (Lisp at: ''st-nil''). self procSetState: m s: 2. self allocAttribute. Lisp at: ''ip-proc'' put: m. Lisp call: ''proc-note-vat!''. Lisp at: ''st-irq-mask'' put: 0. Lisp at: ''st-input-sem'' put: 0. ^Lisp call: ''st-retune!'']. ^0].
    ^0
  ]
  SysRtSched class >> stIrqKey: k [
    <lisp: ''st-irq-key!''>
    Lisp at: ''st-irq-key'' put: k.
    ^Sys interruptKey: k
  ]
  SysRtSched class >> stIrqTrampoline [
    <lisp: ''st-irq-trampoline!''>
    | a |
    (Lisp at: ''st-irq-method'') = 0 ifTrue: [a := Lisp call: ''asm-new'' with: 1 with: 0. Lisp call: ''asm-op!'' with: a with: self opPushSelf with: 0 with: 0. Lisp call: ''asm-op!'' with: a with: self opPushTemp with: 0 with: 0. Lisp call: ''asm-op!'' with: a with: self opSend with: (Lisp call: ''asm-lit!'' with: a with: (Lisp call: ''st-symbol'' with: ''handleInterrupt:'')) with: 1. Lisp call: ''asm-op!'' with: a with: self opPop with: 0 with: 0. Lisp call: ''asm-op!'' with: a with: self opIrqReturn with: 0 with: 0. Lisp at: ''st-irq-method'' put: (Lisp call: ''asm-finish!'' with: a with: (Lisp call: ''st-symbol'' with: ''interrupt'') with: (Lisp at: ''cls-object'')). ^0].
    ^0
  ]
  SysRtSched class >> stOnIrq: n [
    <lisp: ''st-on-irq''>
    | c |
    ((Lisp at: ''st-irq-mask'') or: [(Lisp at: ''st-irq-rcv'') = 0]) ifTrue: [Lisp at: ''st-irq-pending'' put: ((Lisp at: ''st-irq-pending'') bitOr: (1 << n)). ^0].
    Lisp call: ''gc-ensure!'' with: 1024.
    Lisp call: ''ctx-save!''.
    c := Lisp call: ''new-context'' with: (Lisp at: ''st-irq-method'') with: (Lisp at: ''st-irq-rcv'') with: (Lisp at: ''ip-ctx'') with: (Lisp at: ''st-nil'').
    Lisp call: ''oop-at-put!'' with: c with: self cFixed with: (self stInt: n).
    Lisp call: ''ctx-load!'' with: c.
    Lisp at: ''st-irq-mask'' put: 1
  ]
  SysRtSched class >> stIrqUnmask [
    <lisp: ''st-irq-unmask!''>
    | n |
    Lisp at: ''st-irq-mask'' put: 0.
    (Lisp at: ''st-irq-pending'') ifTrue: [n := 0. [n < (Lisp at: ''irq-vectors'')] whileTrue: [((Lisp at: ''st-irq-pending'') bitAnd: (1 << n)) ifTrue: [Sys raise: n]. n := n + 1]. Lisp at: ''st-irq-pending'' put: 0. ^0].
    ^0
  ]
  SysRtSched class >> stIrqUnmaskPreempt [
    <lisp: ''st-irq-unmask-preempt!''>
    self stIrqUnmask.
    (Lisp at: ''st-preempt-due'') ifTrue: [Lisp at: ''st-preempt-due'' put: 0. ^self schedPreempt].
    ^0
  ]
  SysRtSched class >> stIrqReturn [
    <lisp: ''st-irq-return!''>
    | sender |
    sender := self oopAt: (Lisp at: ''ip-ctx'') i: self cSender.
    Lisp call: ''oop-at-put!'' with: (Lisp at: ''ip-ctx'') with: self cSender with: (Lisp at: ''st-nil'').
    Lisp call: ''ctx-load!'' with: sender.
    ^self stIrqUnmaskPreempt
  ]
  SysRtSched class >> stIrqUnwinding: from to: to [
    <lisp: ''st-irq-unwinding!''>
    <var: #c type: ''Oop''>
    <arg: #to type: ''Oop''>
    <arg: #from type: ''Oop''>
    | c |
    c := (from) as: ''Oop''.
    [c ~= to and: [c ~= (Lisp at: ''st-nil'')]] whileTrue: [(self oopAt: c i: self cMethod) = (Lisp at: ''st-irq-method'') ifTrue: [self stIrqUnmask]. c := self oopAt: c i: self cSender]
  ]
  SysRtSched class >> isIrqVector: v [
    <lisp: ''irq-vector?''>
    <arg: #v type: ''Oop''>
    ^(self isInt: v) and: [((self intVal: v) >= 0) and: [(self intVal: v) < (Lisp at: ''irq-vectors'')]]
  ]
  SysRtSched class >> runPrimWithCapa: n argc: argc [
    <lisp: ''run-prim-with-capa!''>
    | r |
    Lisp at: ''ip-sp'' put: (Lisp at: ''ip-sp'') - 1.
    r := Lisp call: ''run-prim-group!'' with: n with: argc - 1.
    r = 0 ifTrue: [Lisp at: ''ip-sp'' put: (Lisp at: ''ip-sp'') + 1].
    ^r
  ]
  SysRtSched class >> stepLineAt: m pc: pc [
    <lisp: ''step-line-at''>
    <arg: #m type: ''Oop''>
    | a best i |
    a := self oopAt: m i: self mLines.
    best := 0.
    i := 0.
    ((self isInt: a) or: [(a = (Lisp at: ''st-nil'')) or: [(self oopClass: a) ~= (Lisp at: ''cls-array'')]]) ifTrue: [^0].
    [(i + 1) < (self oopSize: a)] whileTrue: [(self intVal: (self oopAt: a i: i)) <= pc ifTrue: [best := self intVal: (self oopAt: a i: i + 1)]. i := i + 2].
    ^best
  ]
  SysRtSched class >> stepHomeOf: c [
    <lisp: ''step-home-of''>
    <var: #c2 type: ''Oop''>
    <returns: ''Oop''>
    <arg: #c type: ''Oop''>
    | c2 |
    c2 := (c) as: ''Oop''.
    [(self oopAt: (self oopAt: c2 i: self cMethod) i: self mSel) = (Lisp at: ''st-nil'') and: [(self isPtr: (self oopAt: c2 i: self cOuter)) and: [(self oopAt: c2 i: self cOuter) ~= (Lisp at: ''st-nil'')]]] whileTrue: [c2 := self oopAt: c2 i: self cOuter].
    ^c2
  ]
  SysRtSched class >> stepDepthOf: c [
    <lisp: ''step-depth-of''>
    <var: #c2 type: ''Oop''>
    <arg: #c type: ''Oop''>
    | c2 n |
    c2 := (c) as: ''Oop''.
    n := 0.
    [(self isPtr: c2) and: [c2 ~= (Lisp at: ''st-nil'')]] whileTrue: [n := n + 1. c2 := self oopAt: c2 i: self cSender].
    ^n
  ]
  SysRtSched class >> stepKind: c [
    <lisp: ''step-kind''>
    <arg: #c type: ''Oop''>
    | d k |
    c = (Lisp at: ''step-last'') ifTrue: [^(Lisp at: ''step-last-kind'')].
    d := self stepDepthOf: c.
    k := 0.
    d <= (Lisp at: ''step-floor'') ifTrue: [k := 3] ifFalse: [(Lisp at: ''step-mode'') = 4 ifTrue: [(self oopAt: (self stepHomeOf: c) i: self cMethod) = (Lisp at: ''step-target'') ifTrue: [k := 1]] ifFalse: [d < (Lisp at: ''step-depth'') ifTrue: [k := 2] ifFalse: [(self stepHomeOf: c) = (Lisp at: ''step-home'') ifTrue: [k := 1]]]].
    Lisp at: ''step-last'' put: c.
    Lisp at: ''step-last-kind'' put: k.
    ^k
  ]
  SysRtSched class >> stepDecide [
    <lisp: ''step-decide''>
    | c k |
    c := (Lisp at: ''ip-ctx'').
    (Lisp at: ''st-irq-mask'') ~= 0 ifTrue: [^0].
    (Lisp at: ''step-wait'') ifTrue: [c = (Lisp at: ''step-ctx'') ifTrue: [Lisp at: ''step-wait'' put: 0. (Lisp at: ''step-arrive'') ifTrue: [^1]. ^0]. ^0].
    ((Lisp at: ''step-mode'') = 1 and: [c = (Lisp at: ''step-ctx'')]) ifTrue: [(self stepLineAt: (self oopAt: c i: self cMethod) pc: (Lisp at: ''ip-pc'')) ~= (Lisp at: ''step-line'') ifTrue: [^1]. ^0].
    ((Lisp at: ''step-mode'') = 2 and: [c = (Lisp at: ''step-ctx'')]) ifTrue: [(self stepLineAt: (self oopAt: c i: self cMethod) pc: (Lisp at: ''ip-pc'')) ~= (Lisp at: ''step-line'') ifTrue: [^1]. ^0].
    ((Lisp at: ''step-mode'') = 3 and: [c = (Lisp at: ''step-ctx'')]) ifTrue: [^0].
    k := self stepKind: c.
    k ~= 3 ifTrue: [Lisp at: ''step-entered'' put: 1].
    k = 3 ifTrue: [(Lisp at: ''step-entered'') ifTrue: [^-1]. ^0].
    (Lisp at: ''step-mode'') = 1 ifTrue: [^1].
    (Lisp at: ''step-mode'') = 4 ifTrue: [(k = 1 and: [(self stepLineAt: (self oopAt: c i: self cMethod) pc: (Lisp at: ''ip-pc'')) = (Lisp at: ''step-target-line'')]) ifTrue: [^1]. ^0].
    k = 2 ifTrue: [^1].
    (k = 1 and: [(Lisp at: ''step-mode'') = 2]) ifTrue: [(self stepLineAt: (self oopAt: c i: self cMethod) pc: (Lisp at: ''ip-pc'')) ~= (Lisp at: ''step-line'') ifTrue: [^1]. ^0].
    ^0
  ]
  SysRtSched class >> stepOff [
    <lisp: ''step-off!''>
    Lisp at: ''step-proc'' put: 0.
    Lisp at: ''step-last'' put: 0.
    Lisp at: ''ip-code'' put: (self oopAt: (self oopAt: (Lisp at: ''ip-ctx'') i: self cMethod) i: self mCode) + 24
  ]
  SysRtSched class >> stepStop [
    <lisp: ''step-stop!''>
    | c |
    self stepOff.
    Lisp at: ''step-stop-ctx'' put: (Lisp at: ''ip-ctx'').
    Lisp at: ''step-stops'' put: (Lisp at: ''step-stops'') + 1.
    (Lisp at: ''step-block'') ifTrue: [Lisp call: ''ctx-save!''. Lisp call: ''gc-ensure!'' with: 4096. self stInjectTrampoline. c := Lisp call: ''new-context'' with: (Lisp at: ''st-inject-method'') with: (self oopAt: (Lisp at: ''ip-ctx'') i: self cRcv) with: (Lisp at: ''ip-ctx'') with: (Lisp at: ''st-nil''). self ctxAtPut: c i: self cFixed v: (Lisp at: ''step-block''). Lisp call: ''ctx-escape-chain!'' with: (Lisp at: ''ip-ctx''). ^Lisp call: ''ctx-load!'' with: c].
    ^0
  ]
  SysRtSched class >> opHStep [
    <lisp: ''op-h-step''>
    | d c moves fn |
    Lisp at: ''ip-pc'' put: (Lisp at: ''ip-pc'') - 1.
    Lisp at: ''ip-code'' put: (self oopAt: (self oopAt: (Lisp at: ''ip-ctx'') i: self cMethod) i: self mCode) + 24.
    d := self stepDecide.
    d = 1 ifTrue: [^self stepStop].
    d = -1 ifTrue: [self stepOff].
    "adresse gardée pour une comparaison, valable seulement si gc-moves n''a pas changé"
    c := (Lisp at: ''ip-ctx'') as: ''Word''.
    moves := (Lisp at: ''gc-moves'').
    fn := Memory at: (Lisp at: ''op-table'') + ((Lisp call: ''fetch!'') * 8).
    fn value.
    ((Lisp at: ''step-proc'') and: [((Lisp at: ''gc-moves'') ~= moves or: [(Lisp at: ''ip-ctx'') = c]) and: [(Lisp at: ''ip-proc'') = (Lisp at: ''step-proc'')]]) ifTrue: [Lisp at: ''ip-code'' put: (Lisp at: ''step-trap''). ^0].
    ^0
  ]
  SysRtSched class >> isImm: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^o bitAnd: 3
  ]
  SysRtSched class >> oopFmt: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(Memory at: o + 16) bitAnd: 3
  ]
  SysRtSched class >> oopAt: o i: i [
    <inline>
    <arg: #o type: ''Oop''>
    <returns: ''Oop''>
    ^(Memory at: o + ((i + 3) * 8)) as: ''Oop''
  ]
  SysRtSched class >> stBool: b [
    <inline>
    <returns: ''Oop''>
    ^b ifTrue: [Lisp at: ''st-true''] ifFalse: [Lisp at: ''st-false'']
  ]
  SysRtSched class >> isPtr: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(o bitAnd: 3) not
  ]
  SysRtSched class >> isInt: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^o bitAnd: 1
  ]
  SysRtSched class >> oopByteAt: o i: i [
    <inline>
    <arg: #o type: ''Oop''>
    ^Memory u8At: (o + 24) + i
  ]
  SysRtSched class >> ctxAtPut: o i: i v: v [
    <inline>
    <barrier>
    <arg: #o type: ''Oop''>
    <arg: #v type: ''Oop''>
    ^Memory at: o + ((i + 3) * 8) put: v
  ]
  SysRtSched class >> max: a b: b [
    <inline>
    ^a > b ifTrue: [a] ifFalse: [b]
  ]
  SysRtSched class >> intVal: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^o >> 1
  ]
  SysRtSched class >> arg: argc i: i [
    <inline>
    <returns: ''Oop''>
    ^self oopAt: (Lisp at: ''ip-ctx'') i: (self argSlot: argc i: i)
  ]
  SysRtSched class >> argSlot: argc i: i [
    <inline>
    ^(Lisp at: ''ip-sp'') - ((argc - i) + 1)
  ]
  SysRtSched class >> push: v [
    <arg: #v type: ''Oop''>
    self ctxAtPut: (Lisp at: ''ip-ctx'') i: (Lisp at: ''ip-sp'') v: v.
    Lisp at: ''ip-sp'' put: (Lisp at: ''ip-sp'') + 1
  ]
  SysRtSched class >> oopSize: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(Memory at: o + 16) >> 8
  ]
  SysRtSched class >> min: a b: b [
    <inline>
    ^a < b ifTrue: [a] ifFalse: [b]
  ]
  SysRtSched class >> isFloat: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(o bitAnd: 7) = 2
  ]
  SysRtSched class >> oopClass: o [
    <inline>
    <arg: #o type: ''Oop''>
    <returns: ''Oop''>
    ^(o bitAnd: 3) = 0 ifTrue: [(Memory at: o) as: ''Oop''] ifFalse: [(o bitAnd: 1) = 1 ifTrue: [Lisp at: ''cls-smallint''] ifFalse: [Lisp at: ''cls-smallfloat'']]
  ]
  SysRtSched class >> oopByteAtPut: o i: i v: v [
    <inline>
    <arg: #o type: ''Oop''>
    ^Memory u8At: (o + 24) + i put: v
  ]
  SysRtSched class >> stInt: n [
    <inline>
    <returns: ''Oop''>
    ^((n << 1) bitOr: 1) as: ''Oop''
  ]
  SysRtSched class >> primReturn: argc v: v [
    <inline>
    <arg: #v type: ''Oop''>
    Lisp at: ''ip-sp'' put: (Lisp at: ''ip-sp'') - (argc + 1).
    self push: v.
    ^1
  ]
  SysRtSched class >> opJump [ <constant> ^20 ]
  SysRtSched class >> cFixed [ <constant> ^6 ]
  SysRtSched class >> mLines [ <constant> ^9 ]
  SysRtSched class >> cSender [ <constant> ^0 ]
  SysRtSched class >> opIrqReturn [ <constant> ^24 ]
  SysRtSched class >> cMethod [ <constant> ^3 ]
  SysRtSched class >> opDiscardReturn [ <constant> ^25 ]
  SysRtSched class >> fmtBytes [ <constant> ^1 ]
  SysRtSched class >> opPop [ <constant> ^13 ]
  SysRtSched class >> cRcv [ <constant> ^4 ]
  SysRtSched class >> opSend [ <constant> ^15 ]
  SysRtSched class >> opPushSelf [ <constant> ^0 ]
  SysRtSched class >> mCode [ <constant> ^4 ]
  SysRtSched class >> cOuter [ <constant> ^5 ]
  SysRtSched class >> opPushTemp [ <constant> ^5 ]
  SysRtSched class >> mSel [ <constant> ^5 ]
  SysRtSched class >> timerVector [ <constant> ^31 ]
  SysRtSched class >> stRetune [
    <lisp: ''st-retune!''>
    | p |
    p := (((Lisp at: ''st-next-deadline'') or: [(Lisp at: ''st-input-sem'')]) and: [(Lisp at: ''st-quantum'') = 0 or: [(Lisp at: ''st-quantum'') > self timerPeriod]]) ifTrue: [self timerPeriod] ifFalse: [(Lisp at: ''st-quantum'')].
    ((Lisp at: ''prof-on'') and: [p = 0 or: [p > (Lisp at: ''prof-period'')]]) ifTrue: [p := (Lisp at: ''prof-period'')].
    p ~= (Lisp at: ''st-tick-period'') ifTrue: [Lisp at: ''st-tick-period'' put: p. p > 0 ifTrue: [Sys handler: #stOnTick: at: self tickVector] ifFalse: [Sys handler: -1 at: self tickVector]. ^Sys quantum: p].
    ^0
  ]
  SysRtSched class >> procAllocated: p [
    <lisp: ''proc-allocated''>
    <returns: ''Oop''>
    <arg: #p type: ''Oop''>
    | a |
    a := self oopAt: p i: (Lisp at: ''proc-alloc'').
    (self isInt: a) ifTrue: [^a].
    ^self stInt: 0
  ]
  SysRtSched class >> runPrim3: n argc: argc [
    <lisp: ''run-prim3!''>
    | rcv c pc ctx p k m blk c2 b v vc k2 old t r s t2 v2 v3 arr i s2 |
    rcv := self arg: argc i: 0.
    n caseOf: {[110] -> [Lisp call: ''gc-ensure!'' with: 16384. c := self arg: argc i: 0. pc := Lisp call: ''find-class'' with: ''Process''. (pc ~= 0 and: [(self isPtr: c) and: [((self oopClass: c) = (Lisp at: ''cls-block'')) and: [((self methNargs: (self oopAt: c i: 1)) = 0) and: [self schedEnsureMain]]]]) ifTrue: [ctx := Lisp call: ''new-context'' with: (self oopAt: c i: 1) with: (self oopAt: c i: 2) with: (Lisp at: ''st-nil'') with: (self oopAt: c i: 0). p := Lisp call: ''new-instance'' with: pc. self oopAtPut: p i: 0 v: ctx. self oopAtPut: p i: 1 v: (self stInt: (self curPrio)). self oopAtPut: p i: 2 v: (self stInt: 4). self oopAtPut: p i: 4 v: (self stInt: 0). self oopAtPut: p i: 6 v: (self stInt: 0). ((Lisp at: ''ip-proc'') ~= 0 and: [((self oopSize: p) > (Lisp at: ''proc-vat'')) and: [(self oopSize: (Lisp at: ''ip-proc'')) > (Lisp at: ''proc-vat'')]]) ifTrue: [self oopAtPut: p i: (Lisp at: ''proc-vat'') v: (self oopAt: (Lisp at: ''ip-proc'') i: (Lisp at: ''proc-vat''))]. ((Lisp at: ''ip-proc'') ~= 0 and: [((self oopSize: p) > (Lisp at: ''proc-budget'')) and: [(self oopSize: (Lisp at: ''ip-proc'')) > (Lisp at: ''proc-budget'')]]) ifTrue: [self oopAtPut: p i: (Lisp at: ''proc-budget'') v: (self oopAt: (Lisp at: ''ip-proc'') i: (Lisp at: ''proc-budget''))]. ((Lisp at: ''ip-proc'') ~= 0 and: [((self oopSize: p) > self procPort) and: [(self oopSize: (Lisp at: ''ip-proc'')) > self procPort]]) ifTrue: [self oopAtPut: p i: self procPort v: (self oopAt: (Lisp at: ''ip-proc'') i: self procPort)]. self procsAdd: p. ^self primReturn: argc v: p]. ^0]. [111] -> [((self isProcObj: rcv) and: [(Lisp at: ''ip-proc'') ~= 0]) ifTrue: [(self procState: rcv) = 4 ifTrue: [self procReady: rcv]. self primReturn: argc v: rcv. self schedPreempt. ^1]. ^0]. [112] -> [((self isProcObj: rcv) and: [(Lisp at: ''ip-proc'') ~= 0]) ifTrue: [self primReturn: argc v: rcv. rcv = (Lisp at: ''ip-proc'') ifTrue: [self procSetState: rcv s: 4. self schedReschedule] ifFalse: [((self procState: rcv) = 1 or: [(self procState: rcv) = 3]) ifTrue: [self oopAtPut: rcv i: 5 v: (Lisp at: ''st-nil''). self procSetState: rcv s: 4]]. ^1]. ^0]. [113] -> [((self isProcObj: rcv) and: [((Lisp at: ''ip-proc'') ~= 0) and: [(self oopAt: rcv i: 6) ~= (self stInt: 1)]]) ifTrue: [self primReturn: argc v: rcv. self procSetState: rcv s: 5. self procsRemove: rcv. rcv = (Lisp at: ''ip-proc'') ifTrue: [self schedReschedule]. ^1]. ^0]. [115] -> [k := self arg: argc i: 1. ((self isProcObj: rcv) and: [(self isInt: k) and: [((self intVal: k) >= 1) and: [(self intVal: k) <= 9]]]) ifTrue: [self oopAtPut: rcv i: 1 v: k. self primReturn: argc v: rcv. (Lisp at: ''ip-proc'') ~= 0 ifTrue: [self schedPreempt]. ^1]. ^0]. [116] -> [Lisp call: ''gc-ensure!'' with: 16384. (self schedEnsureMain) ifTrue: [self primReturn: argc v: (self arg: argc i: 0). self procReady: (Lisp at: ''ip-proc''). self schedReschedule. ^1]. ^0]. [117] -> [Lisp call: ''gc-ensure!'' with: 16384. (self schedEnsureMain) ifTrue: [^self primReturn: argc v: (Lisp at: ''ip-proc'')]. ^0]. [118] -> [Lisp call: ''gc-ensure!'' with: 16384. rcv := self arg: argc i: 0. (self schedEnsureMain) ifTrue: [self semSignal: rcv. self primReturn: argc v: rcv. self schedPreempt. ^1]. ^0]. [119] -> [Lisp call: ''gc-ensure!'' with: 16384. rcv := self arg: argc i: 0. (self schedEnsureMain) ifTrue: [self primReturn: argc v: rcv. (self semSignals: rcv) > 0 ifTrue: [self oopAtPut: rcv i: 0 v: (self stInt: (self semSignals: rcv) - 1)] ifFalse: [self oopAtPut: (Lisp at: ''ip-proc'') i: 5 v: rcv. self procSetState: (Lisp at: ''ip-proc'') s: 3. self schedReschedule]. ^1]. ^0]. [168] -> [Lisp call: ''gc-ensure!'' with: 4096. rcv := self arg: argc i: 0. ((self isProcObj: rcv) and: [((Lisp at: ''ip-proc'') ~= 0) and: [(rcv ~= (Lisp at: ''ip-proc'')) and: [((self oopAt: rcv i: 6) ~= (self stInt: 1)) and: [(self procState: rcv) < 5]]]]) ifTrue: [m := Lisp call: ''lookup'' with: (self oopClass: rcv) with: (Lisp call: ''st-symbol'' with: ''terminateActive''). m = 0 ifTrue: [^0]. self oopAtPut: rcv i: 0 v: (Lisp call: ''new-context'' with: m with: rcv with: (self oopAt: rcv i: 0) with: (Lisp at: ''st-nil'')). self oopAtPut: rcv i: 5 v: (Lisp at: ''st-nil''). (self procPrio: rcv) < (self curPrio) ifTrue: [self oopAtPut: rcv i: 1 v: (self stInt: (self curPrio))]. self procReadyFront: rcv. self primReturn: argc v: rcv. ^1]. ^0]. [171] -> [Lisp call: ''gc-ensure!'' with: 4096. self stInjectTrampoline. rcv := self arg: argc i: 0. blk := self arg: argc i: 1. ((self isProcObj: rcv) and: [((Lisp at: ''ip-proc'') ~= 0) and: [(rcv ~= (Lisp at: ''ip-proc'')) and: [((self procState: rcv) < 5) and: [(self isPtr: blk) and: [((self oopClass: blk) = (Lisp at: ''cls-block'')) and: [(self methNargs: (self oopAt: blk i: 1)) = 0]]]]]]) ifTrue: [c2 := Lisp call: ''new-context'' with: (Lisp at: ''st-inject-method'') with: rcv with: (self oopAt: rcv i: 0) with: (Lisp at: ''st-nil''). self oopAtPut: c2 i: self cFixed v: blk. self oopAtPut: rcv i: 0 v: c2. (self procState: rcv) = 3 ifTrue: [self oopAtPut: rcv i: 5 v: (Lisp at: ''st-nil''). self procReady: rcv]. self primReturn: argc v: rcv. self schedPreempt. ^1]. ^0]. [315] -> [b := self arg: argc i: 1. ((self isProcObj: rcv) and: [((self oopSize: rcv) > (Lisp at: ''proc-budget'')) and: [((self procVatOfActive) = (Lisp at: ''st-nil'')) and: [b = (Lisp at: ''st-nil'') or: [(self isInt: b) and: [(self intVal: b) >= 0]]]]]) ifTrue: [b ~= (Lisp at: ''st-nil'') ifTrue: [Lisp at: ''budgets-on'' put: 1]. self oopAtPut: rcv i: (Lisp at: ''proc-budget'') v: b. ^self primReturn: argc v: rcv]. ^0]. [316] -> [((self isProcObj: rcv) and: [(self oopSize: rcv) > (Lisp at: ''proc-budget'')]) ifTrue: [rcv = (Lisp at: ''ip-proc'') ifTrue: [self allocAttribute]. ^self primReturn: argc v: (self procAllocated: rcv)]. ^0]. [309] -> [v := self arg: argc i: 1. vc := Lisp call: ''find-class'' with: ''Vat''. ((self isProcObj: rcv) and: [((self oopSize: rcv) > (Lisp at: ''proc-vat'')) and: [(vc ~= 0) and: [(v = (Lisp at: ''st-nil'') or: [(self isPtr: v) and: [(self oopClass: v) = vc]]) and: [((self procVatOfActive) = (Lisp at: ''st-nil'') or: [v ~= (Lisp at: ''st-nil'') and: [((self oopSize: v) > 0) and: [Lisp call: ''vsym-may-use?'' with: (self oopAt: v i: 0)]]]) and: [((self procState: rcv) = 4) and: [(self isPtr: (self oopAt: rcv i: 0)) and: [((self oopAt: (self oopAt: rcv i: 0) i: self cPc) = (self stInt: 0)) and: [(self oopAt: (self oopAt: rcv i: 0) i: 0) = (Lisp at: ''st-nil'')]]]]]]]]) ifTrue: [self oopAtPut: rcv i: (Lisp at: ''proc-vat'') v: v. ^self primReturn: argc v: rcv]. ^0]. [164] -> [k2 := self arg: argc i: 1. old := (Lisp at: ''st-quantum''). ((self isInt: k2) and: [(self intVal: k2) >= 0]) ifTrue: [Lisp at: ''st-quantum'' put: (self intVal: k2). Lisp at: ''st-slice-used'' put: 0. self stRetune. ^self primReturn: argc v: (self stInt: old)]. ^0]. [165] -> [((Lisp at: ''gc-phase'') and: [(Lisp at: ''st-idle-gc-done'') not]) ifTrue: [Lisp at: ''st-idle-gc-done'' put: 1. Lisp call: ''gc-idle-work!'']. t := (Lisp at: ''st-next-deadline'') ifTrue: [self max: 0 b: (Lisp at: ''st-next-deadline'') - (Sys clock)] ifFalse: [-1]. r := (Lisp at: ''st-input-sem'') ifTrue: [Sys idle: t] ifFalse: [Sys idleQuiet: t]. self stCheckDeadline. r = 1 ifTrue: [self stInputWake]. r = 3 ifTrue: [^Lisp call: ''st-fail!'' with: ''deadlock: no runnable process'']. self primReturn: argc v: rcv. self schedPreempt. ^1]. [172] -> [^self primReturn: argc v: (self stBool: (Sys inputReady))]. [173] -> [s := self arg: argc i: 1. ((self isPtr: s) and: [(self oopClass: s) = (Lisp call: ''find-class'' with: ''Semaphore'')]) ifTrue: [Lisp at: ''st-input-sem'' put: s. self stRetune. ^self primReturn: argc v: rcv]. ^0]. [174] -> [Lisp call: ''gc-ensure!'' with: 16384. (self schedEnsureMain) ifTrue: [^self primReturn: argc v: (self schedMainProc)]. ^0]. [175] -> [self stInputWake. self primReturn: argc v: (self arg: argc i: 0). self schedPreempt. ^1]. [166] -> [t2 := self arg: argc i: 1. t2 = (Lisp at: ''st-nil'') ifTrue: [Lisp at: ''st-next-deadline'' put: 0. self stRetune. ^self primReturn: argc v: rcv]. (self isInt: t2) ifTrue: [Lisp at: ''st-next-deadline'' put: (self max: 1 b: (self intVal: t2)). self stRetune. self stCheckDeadline. ^self primReturn: argc v: rcv]. ^0]. [167] -> [^self primReturn: argc v: (self stInt: (Sys clock))]. [122] -> [((self isPtr: rcv) and: [(self oopClass: rcv) = (Lisp at: ''cls-context'')]) ifTrue: [v2 := self arg: argc i: 1. self stIrqUnwinding: (Lisp at: ''ip-ctx'') to: rcv. Lisp at: ''ip-ctx'' put: rcv. Lisp call: ''ctx-cache!''. (Lisp call: ''do-return!'' with: v2) ifTrue: [Lisp call: ''st-abort!'' with: 2]. ^1]. ^0]. [126] -> [((self isPtr: rcv) and: [(self oopClass: rcv) = (Lisp at: ''cls-context'')]) ifTrue: [v3 := self arg: argc i: 1. self stIrqUnwinding: (Lisp at: ''ip-ctx'') to: rcv. Lisp at: ''ip-ctx'' put: rcv. Lisp call: ''ctx-cache!''. Lisp call: ''finish-return!'' with: v3. ^1]. ^0]. [125] -> [Lisp call: ''ctx-escape-chain!'' with: (Lisp at: ''ip-ctx''). ^self primReturn: argc v: (Lisp at: ''ip-ctx'')]. [133] -> [Lisp call: ''gc-ensure!'' with: (Lisp at: ''glob-count'') * 16. arr := Lisp call: ''array-new'' with: (Lisp at: ''glob-count''). i := 0. [i < (Lisp at: ''glob-count'')] whileTrue: [self oopAtPut: arr i: i v: (Lisp call: ''st-string'' with: (SysRtBase vecGet: (Lisp at: ''glob-names'') i: i)). i := i + 1]. ^self primReturn: argc v: arr]. [134] -> [(self isStSysArgsOk: argc k: 3) ifTrue: [^self stSysPrim: argc dir: (0 as: ''Oop'')]. ^0]. [169] -> [((self isStSysArgsOk: argc k: 3) and: [Lisp call: ''bytes-obj?'' with: (self arg: argc i: 4)]) ifTrue: [^self stSysPrim: argc dir: (self arg: argc i: 4)]. ^0]. [177] -> [((self isStSysArgsOk: argc k: 3) and: [(Lisp call: ''bytes-obj?'' with: (self arg: argc i: 4)) and: [Lisp call: ''bytes-obj?'' with: (self arg: argc i: 5)]]) ifTrue: [Sys op: 42 p1: (self sysPtr: (self arg: argc i: 5)) l1: (self sysLen: (self arg: argc i: 5)) p2: 0 l2: 0. ^self stSysPrim: argc dir: (self arg: argc i: 4)]. ^0]. [170] -> [((Lisp call: ''bytes-obj?'' with: rcv) and: [((self oopSize: rcv) > 0) and: [(self oopByteAt: rcv i: 0) = 47]]) ifTrue: [^self primReturn: argc v: (self normalizePath: argc)]. ^0]. [135] -> [s2 := self stSysResult. s2 = (Lisp at: ''st-nil'') ifTrue: [Lisp call: ''gc-ensure!'' with: 64. ^self primReturn: argc v: (Lisp call: ''oop-alloc'' with: (Lisp at: ''cls-string'') with: self fmtBytes with: 0)]. ^self primReturn: argc v: s2]. [136] -> [Lisp call: ''repl-color!'' with: ''31''. Lisp call: ''st-puts'' with: ''Error: ''. (Lisp call: ''bytes-obj?'' with: (self arg: argc i: 1)) ifTrue: [Lisp call: ''st-put-str'' with: (self arg: argc i: 1)]. Lisp call: ''st-putc'' with: 10. Lisp call: ''repl-color!'' with: ''0''. (Lisp at: ''repl-mode'') ifTrue: [Lisp call: ''st-abort!'' with: 1. ^self primReturn: argc v: (Lisp at: ''st-nil'')]. ^Lisp call: ''st-fatal!'' with: 9]. [130] -> [^self primReturn: argc v: (self stInt: (Sys readKey))]. [131] -> [Sys flush. ^self primReturn: argc v: rcv]. [132] -> [^self primReturn: argc v: (self stInt: (Sys terminalSize))]} otherwise: [^(Lisp at: ''prim-unknown'')]
  ]
  SysRtSched class >> runPrim6: n argc: argc [
    <lisp: ''run-prim6!''>
    | rcv v on on2 old k old2 v2 |
    rcv := self arg: argc i: 0.
    n caseOf: {[158] -> [v := self arg: argc i: 1. on := self arg: argc i: 2. ((self isIrqVector: v) and: [on = (Lisp at: ''st-true'') or: [on = (Lisp at: ''st-false'')]]) ifTrue: [self stIrqTrampoline. Lisp at: ''st-irq-rcv'' put: rcv. on = (Lisp at: ''st-true'') ifTrue: [Sys handler: #stOnIrq: at: (self intVal: v)] ifFalse: [Sys handler: -1 at: (self intVal: v)]. ^self primReturn: argc v: rcv]. ^0]. [159] -> [on2 := self arg: argc i: 1. old := (Lisp at: ''st-irq-mask''). (on2 = (Lisp at: ''st-true'') or: [on2 = (Lisp at: ''st-false'')]) ifTrue: [on2 = (Lisp at: ''st-true'') ifTrue: [Lisp at: ''st-irq-mask'' put: 1] ifFalse: [self stIrqUnmask]. self primReturn: argc v: (self stBool: old). on2 = (Lisp at: ''st-false'') ifTrue: [self stIrqUnmaskPreempt]. ^1]. ^0]. [160] -> [k := self arg: argc i: 1. old2 := (Lisp at: ''st-irq-key'') ifTrue: [self stInt: (Lisp at: ''st-irq-key'')] ifFalse: [(Lisp at: ''st-nil'')]. k = (Lisp at: ''st-nil'') ifTrue: [self stIrqKey: 0. ^self primReturn: argc v: old2]. ((self isInt: k) and: [(self intVal: k) > 0]) ifTrue: [self stIrqKey: (self intVal: k). ^self primReturn: argc v: old2]. ^0]. [161] -> [v2 := self arg: argc i: 1. (self isIrqVector: v2) ifTrue: [Sys raise: (self intVal: v2). ^self primReturn: argc v: rcv]. ^0]. [162] -> [Lisp call: ''repl-color!'' with: ''33''. Lisp call: ''st-puts'' with: ((Lisp at: ''repl-mode'') ifTrue: [''^C Interrupted''] ifFalse: [''Interrupted'']). Lisp call: ''st-putc'' with: 10. (Lisp at: ''repl-mode'') not ifTrue: [Lisp call: ''st-backtrace'']. Lisp call: ''repl-color!'' with: ''0''. (Lisp at: ''repl-mode'') ifTrue: [Lisp call: ''st-abort!'' with: 1. Lisp at: ''st-interrupted'' put: 1. ^self primReturn: argc v: (Lisp at: ''st-nil'')]. ^Lisp call: ''st-fatal!'' with: 9]. [163] -> [Lisp at: ''st-quit'' put: 1. ^self primReturn: argc v: (Lisp at: ''st-nil'')]} otherwise: [^(Lisp at: ''prim-unknown'')]
  ]
  SysRtSched class >> primDispatchInit [
    <lisp: ''prim-dispatch-init!''>
    Lisp at: ''prim-groups'' put: (SysRtBase malloc: 8 * 12).
    Memory at: (Lisp at: ''prim-groups'') + (1 * 8) put: (Lisp addressOf: ''run-prim!'').
    Memory at: (Lisp at: ''prim-groups'') + (2 * 8) put: (Lisp addressOf: ''run-prim2!'').
    Memory at: (Lisp at: ''prim-groups'') + (3 * 8) put: #runPrim3:argc:.
    Memory at: (Lisp at: ''prim-groups'') + (4 * 8) put: (Lisp addressOf: ''run-prim4!'').
    Memory at: (Lisp at: ''prim-groups'') + (5 * 8) put: (Lisp addressOf: ''run-prim5!'').
    Memory at: (Lisp at: ''prim-groups'') + (6 * 8) put: #runPrim6:argc:.
    Memory at: (Lisp at: ''prim-groups'') + (7 * 8) put: (Lisp addressOf: ''run-prim7!'').
    Memory at: (Lisp at: ''prim-groups'') + (8 * 8) put: (Lisp addressOf: ''run-prim8!'').
    Memory at: (Lisp at: ''prim-groups'') + (9 * 8) put: (Lisp addressOf: ''run-prim9!'').
    Memory at: (Lisp at: ''prim-groups'') + (10 * 8) put: (Lisp addressOf: ''run-prim10!'').
    ^Memory at: (Lisp at: ''prim-groups'') + (11 * 8) put: (Lisp addressOf: ''run-prim11!'')
  ]
  SysRtSched class >> runPrimGroup: n argc: argc [
    <lisp: ''run-prim-group!''>
    | g fn |
    g := (n > 0 and: [n < (Lisp at: ''prim-max'')]) ifTrue: [Memory u8At: (Lisp at: ''prim-group'') + n] ifFalse: [0].
    g > 0 ifTrue: [fn := Memory at: (Lisp at: ''prim-groups'') + (g * 8). ^fn value: n value: argc].
    ^0
  ]
  SysRtSched class >> runPrimDispatch: n argc: argc [
    <lisp: ''run-prim-dispatch!''>
    | g fn fn2 |
    (Lisp at: ''fwd-live'') ifTrue: [Lisp call: ''fwd-fix-stack!'' with: argc + 1].
    g := (n > 0 and: [n < (Lisp at: ''prim-max'')]) ifTrue: [Memory u8At: (Lisp at: ''prim-group'') + n] ifFalse: [0].
    ((Lisp at: ''vmw-sealed'') and: [Lisp call: ''vmw-sealed-denied?'' with: n]) ifTrue: [^0].
    (g > 0 and: [(Lisp call: ''prim-genre-of'' with: n) = 0]) ifTrue: [fn := Memory at: (Lisp at: ''prim-groups'') + (g * 8). ^fn value: n value: argc].
    (Lisp call: ''port-wanted?'' with: n) ifTrue: [^Lisp call: ''port-dispatch!'' with: n with: argc].
    ((Lisp call: ''prim-genre-of'' with: n) > 0 and: [(argc > 0) and: [Lisp call: ''capa?'' with: (self arg: argc i: argc)]]) ifTrue: [(Lisp call: ''capa-allows?'' with: (self arg: argc i: argc) with: (Lisp call: ''prim-genre-of'' with: n)) ifTrue: [^self runPrimWithCapa: n argc: argc]. ^0].
    ((Lisp at: ''st-in-vat'') and: [(Lisp call: ''vat-denied?'' with: n) and: [(Lisp call: ''cap-granted?'' with: (Lisp call: ''vat-denied?'' with: n)) not]]) ifTrue: [Lisp call: ''vat-deny-note!'' with: n. ^0].
    g > 0 ifTrue: [fn2 := Memory at: (Lisp at: ''prim-groups'') + (g * 8). ^fn2 value: n value: argc].
    ^0
  ]
  SysRtSched class >> methNargs: m [
    <inline>
    <arg: #m type: ''Oop''>
    ^self intVal: (self oopAt: m i: 0)
  ]
  SysRtSched class >> oopAtPut: o i: i v: v [
    <inline>
    <barrier>
    <arg: #o type: ''Oop''>
    <arg: #v type: ''Oop''>
    | p |
    p := o + (24 + (8 * i)).
    Memory at: p put: v.
    ^Lisp call: ''wb-at!'' with: o with: p with: v
  ]
  SysRtSched class >> procPort [ <constant> ^15 ]
  SysRtSched class >> cPc [ <constant> ^1 ]
  SysRtSched class >> tickVector [ <constant> ^30 ]
  SysRtSched class >> timerPeriod [ <constant> ^100000 ]

  SysRtSched class >> isStepping [
    <lisp: ''stepping?''>
    self invNoStepping ifTrue: [^0].
    ^(Lisp at: ''step-proc'') as: ''Word''
  ]
  SysRtSched class >> stepPrim: n argc: argc [
    <lisp: ''step-prim!''>
    | b old m c fl f l m2 fl2 |
    n = 292 ifTrue: [b := self arg: argc i: 1. old := (Lisp at: ''step-block''). (b = (Lisp at: ''st-nil'') or: [(self isPtr: b) and: [(self oopClass: b) = (Lisp at: ''cls-block'')]]) ifTrue: [Lisp at: ''step-block'' put: (b = (Lisp at: ''st-nil'') ifTrue: [0] ifFalse: [b]). ^self primReturn: argc v: (old ifTrue: [old] ifFalse: [(Lisp at: ''st-nil'')])]. ^0].
    n = 293 ifTrue: [m := self arg: argc i: 1. c := self arg: argc i: 2. fl := self arg: argc i: 3. f := self arg: argc i: 4. (self invNoStepping or: [((Lisp at: ''ip-proc'') = 0) or: [((self isInt: m) not) or: [((self intVal: m) < 1) or: [((self intVal: m) > 3) or: [(self isInt: c) or: [((self oopClass: c) ~= (Lisp at: ''cls-context'')) or: [(self isInt: fl) or: [((self oopClass: fl) ~= (Lisp at: ''cls-context'')) or: [(self isInt: f) not]]]]]]]]]) ifTrue: [^0]. Lisp at: ''step-proc'' put: (Lisp at: ''ip-proc''). Lisp call: ''mc-flush!''. Lisp at: ''step-mode'' put: (self intVal: m). Lisp at: ''step-ctx'' put: c. Lisp at: ''step-home'' put: (self stepHomeOf: c). Lisp at: ''step-depth'' put: (self stepDepthOf: ((self intVal: m) = 2 ifTrue: [(Lisp at: ''step-home'')] ifFalse: [c])). Lisp at: ''step-line'' put: (self stepLineAt: (self oopAt: c i: self cMethod) pc: (self intVal: (self oopAt: c i: self cPc))). Lisp at: ''step-floor'' put: (self stepDepthOf: fl). Lisp at: ''step-wait'' put: ((self intVal: f) bitAnd: 1). Lisp at: ''step-arrive'' put: ((self intVal: f) bitAnd: 2) >> 1. Lisp at: ''step-entered'' put: 1. Lisp at: ''step-last'' put: 0. ^self primReturn: argc v: (Lisp at: ''st-true'')].
    n = 294 ifTrue: [l := self arg: argc i: 1. m2 := self arg: argc i: 2. fl2 := self arg: argc i: 3. (self invNoStepping or: [((Lisp at: ''ip-proc'') = 0) or: [((self isInt: l) not) or: [(self isInt: m2) or: [((self oopClass: m2) ~= (Lisp at: ''cls-method'')) or: [(self isInt: fl2) or: [(self oopClass: fl2) ~= (Lisp at: ''cls-context'')]]]]]]) ifTrue: [^0]. Lisp at: ''step-proc'' put: (Lisp at: ''ip-proc''). Lisp call: ''mc-flush!''. Lisp at: ''step-mode'' put: 4. Lisp at: ''step-ctx'' put: 0. Lisp at: ''step-target'' put: m2. Lisp at: ''step-target-line'' put: (self intVal: l). Lisp at: ''step-floor'' put: (self stepDepthOf: fl2). Lisp at: ''step-wait'' put: 0. Lisp at: ''step-arrive'' put: 0. Lisp at: ''step-entered'' put: 0. Lisp at: ''step-last'' put: 0. ^self primReturn: argc v: (Lisp at: ''st-true'')].
    n = 295 ifTrue: [^self primReturn: argc v: ((Lisp at: ''step-stop-ctx'') ifTrue: [(Lisp at: ''step-stop-ctx'')] ifFalse: [(Lisp at: ''st-nil'')])].
    n = 296 ifTrue: [Lisp at: ''step-proc'' put: 0. Lisp at: ''step-last'' put: 0. ^self primReturn: argc v: (self stInt: (Lisp at: ''step-stops''))].
    ^(Lisp at: ''prim-unknown'')
  ]
  "fait de l''invariant inv-no-stepping (17-invariants) : 1, plié par SysCompiler tant qu''il tient"
  SysRtSched class >> invNoStepping [ <inline> <invariant: ''inv-no-stepping''> ^Lisp at: ''inv-no-stepping'' ]

]' ]
  "30-interp.lisp et 32-optimized.lisp : interpréteur (contextes, envois, retours, boucle run-fast!, gestionnaires des bytecodes, envois spéciaux) et versions optimisées liées (désoptimisation) ; étape 8 (#308) ; finish-return! et run! restent en Lisp (une valeur gardée sur le seul chemin qui ne collecte pas)"
  SysRuntime class >> interpSource [ ^'SysModule subclass: SysRtInterp [
  SysRtInterp class >> ctxCache [
    <lisp: ''ctx-cache!''>
    | m j |
    (Lisp at: ''ip-ctx'') < (Lisp at: ''nur-lo'') ifTrue: [(Lisp at: ''ip-ctx'') ~= (Lisp at: ''ctx-touched'') ifTrue: [Lisp call: ''rs-add!'' with: (Lisp at: ''ip-ctx''). Lisp at: ''ctx-touched'' put: (Lisp at: ''ip-ctx'')]].
    m := self oopAt: (Lisp at: ''ip-ctx'') i: self cMethod.
    Lisp at: ''ip-code'' put: (self oopAt: m i: self mCode) + 24.
    Lisp at: ''ip-lits'' put: (self oopAt: m i: self mLits).
    j := self oopAt: m i: self mJit.
    j < -1 ifTrue: [Lisp call: ''stjit-enter!'' with: m] ifFalse: [j = -1 ifTrue: [self optDeadEnter: m]].
    (self stepping and: [(Lisp at: ''ip-proc'') = (Lisp at: ''step-proc'')]) ifTrue: [Lisp at: ''ip-code'' put: (Lisp at: ''step-trap''). ^0].
    ^0
  ]
  SysRtInterp class >> ctxSave [
    <lisp: ''ctx-save!''>
    <inline>
    self ctxAtPut: (Lisp at: ''ip-ctx'') i: self cPc v: (self stInt: (Lisp at: ''ip-pc'')).
    ^self ctxAtPut: (Lisp at: ''ip-ctx'') i: self cSp v: (self stInt: (Lisp at: ''ip-sp''))
  ]
  SysRtInterp class >> ctxLoad: c [
    <lisp: ''ctx-load!''>
    <inline>
    <arg: #c type: ''Oop''>
    Lisp at: ''ip-ctx'' put: c.
    Lisp at: ''ip-pc'' put: (self intVal: (self oopAt: c i: self cPc)).
    Lisp at: ''ip-sp'' put: (self intVal: (self oopAt: c i: self cSp)).
    ^self ctxCache
  ]
  SysRtInterp class >> curMethod [
    <lisp: ''cur-method''>
    <inline>
    <returns: ''Oop''>
    ^self oopAt: (Lisp at: ''ip-ctx'') i: self cMethod
  ]
  SysRtInterp class >> curRcv [
    <lisp: ''cur-rcv''>
    <inline>
    <returns: ''Oop''>
    ^self oopAt: (Lisp at: ''ip-ctx'') i: self cRcv
  ]
  SysRtInterp class >> pop [
    <lisp: ''pop!''>
    <inline>
    <returns: ''Oop''>
    Lisp at: ''ip-sp'' put: (Lisp at: ''ip-sp'') - 1.
    ^self oopAt: (Lisp at: ''ip-ctx'') i: (Lisp at: ''ip-sp'')
  ]
  SysRtInterp class >> top [
    <lisp: ''top!''>
    <inline>
    <returns: ''Oop''>
    ^self oopAt: (Lisp at: ''ip-ctx'') i: (Lisp at: ''ip-sp'') - 1
  ]
  SysRtInterp class >> fetch [
    <lisp: ''fetch!''>
    <inline>
    | b |
    b := Memory u8At: (Lisp at: ''ip-code'') + (Lisp at: ''ip-pc'').
    Lisp at: ''ip-pc'' put: (Lisp at: ''ip-pc'') + 1.
    ^b
  ]
  SysRtInterp class >> fetch16 [
    <lisp: ''fetch16!''>
    <inline>
    | v |
    v := Memory u16At: (Lisp at: ''ip-code'') + (Lisp at: ''ip-pc'').
    Lisp at: ''ip-pc'' put: (Lisp at: ''ip-pc'') + 2.
    ^v
  ]
  SysRtInterp class >> curLit: i [
    <lisp: ''cur-lit''>
    <inline>
    <returns: ''Oop''>
    ^self oopAt: (Lisp at: ''ip-lits'') i: i
  ]
  SysRtInterp class >> stClassName: o [
    <lisp: ''st-class-name''>
    <returns: ''Oop''>
    <arg: #o type: ''Oop''>
    ^Lisp call: ''class-name'' with: (self oopClass: o)
  ]
  SysRtInterp class >> stBacktrace [
    <lisp: ''st-backtrace''>
    | c m |
    c := (Lisp at: ''ip-ctx'').
    [c ~= (Lisp at: ''st-nil'')] whileTrue: [m := self oopAt: c i: self cMethod. Lisp call: ''st-puts'' with: ''  ''. (self methOwner: m) ~= (Lisp at: ''st-nil'') ifTrue: [self putClassName: (self methOwner: m)]. Lisp call: ''st-puts'' with: ''>>''. (self methSel: m) = (Lisp at: ''st-nil'') ifTrue: [Lisp call: ''st-puts'' with: ''<block>''] ifFalse: [Lisp call: ''st-put-str'' with: (self methSel: m)]. Lisp call: ''st-putc'' with: 10. c := self oopAt: c i: self cSender]
  ]
  SysRtInterp class >> stFail: msg [
    <lisp: ''st-fail!''>
    <inline>
    Lisp call: ''st-puts'' with: msg.
    Lisp call: ''st-putc'' with: 10.
    self stBacktrace.
    ^Lisp call: ''st-fatal!'' with: 9
  ]
  SysRtInterp class >> putClassName: c [
    <lisp: ''put-class-name!''>
    <arg: #c type: ''Oop''>
    (self oopClass: c) = (Lisp at: ''cls-metaclass'') ifTrue: [Lisp call: ''st-put-str'' with: (Lisp call: ''class-name'' with: (self oopAt: c i: self clsThis)). ^Lisp call: ''st-puts'' with: '' class''].
    ^Lisp call: ''st-put-str'' with: (Lisp call: ''class-name'' with: c)
  ]
  SysRtInterp class >> dnu: sel rcv: rcv [
    <lisp: ''dnu!''>
    <arg: #rcv type: ''Oop''>
    <arg: #sel type: ''Oop''>
    Lisp call: ''st-puts'' with: ''doesNotUnderstand: ''.
    self putClassName: (self oopClass: rcv).
    Lisp call: ''st-puts'' with: ''>>''.
    Lisp call: ''st-put-str'' with: sel.
    Lisp call: ''st-putc'' with: 10.
    self stBacktrace.
    ^Lisp call: ''st-fatal!'' with: 3
  ]
  SysRtInterp class >> newContext: m rcv: rcv sender: sender outer: outer [
    <lisp: ''new-context''>
    <var: #c type: ''Oop''>
    <arg: #sender type: ''Oop''>
    <arg: #rcv type: ''Oop''>
    <arg: #outer type: ''Oop''>
    <arg: #m type: ''Oop''>
    <returns: ''Oop''>
    | nt c |
    nt := (self methNargs: m) + (self methNtemps: m).
    c := (self ctxAlloc: (self cFixed + nt) + (self methStack: m) nt: nt) as: ''Oop''.
    self ctxAtPut: c i: self cSender v: sender.
    self ctxAtPut: c i: self cPc v: (self stInt: 0).
    self ctxAtPut: c i: self cSp v: (self stInt: self cFixed + nt).
    self ctxAtPut: c i: self cMethod v: m.
    self ctxAtPut: c i: self cRcv v: rcv.
    self ctxAtPut: c i: self cOuter v: outer.
    ^c
  ]
  SysRtInterp class >> ctxEscape: c [
    <lisp: ''ctx-escape!''>
    <inline>
    <arg: #c type: ''Oop''>
    ^Memory at: c + 16 put: ((Memory at: c + 16) bitOr: self metaEscaped)
  ]
  SysRtInterp class >> ctxEscapeChain: c [
    <lisp: ''ctx-escape-chain!''>
    <inline>
    <var: #c2 type: ''Oop''>
    <arg: #c type: ''Oop''>
    | c2 |
    c2 := c.
    [c2 and: [c2 ~= (Lisp at: ''st-nil'')]] whileTrue: [self ctxEscape: c2. c2 := self oopAt: c2 i: self cSender]
  ]
  SysRtInterp class >> ctxAlloc: n nt: nt [
    <lisp: ''ctx-alloc''>
    <var: #c type: ''Oop''>
    <returns: ''Oop''>
    | c caNext |
    c := (0) as: ''Oop''.
    n < self ctxFreeMax ifTrue: [c := (Memory at: (Lisp at: ''ctx-free'') + (n * 8)) as: ''Oop''].
    c ifTrue: [caNext := self oopAt: c i: self cSender. Memory at: (Lisp at: ''ctx-free'') + (n * 8) put: (caNext = (Lisp at: ''st-nil'') ifTrue: [0] ifFalse: [caNext]). Memory at: c + 16 put: n << 8. Memory fill: c + (8 * (3 + self cFixed)) words: n - self cFixed with: (Lisp at: ''st-nil'')] ifFalse: [c := Lisp call: ''oop-alloc'' with: (Lisp at: ''cls-context'') with: self fmtPtr with: n].
    ^c
  ]
  SysRtInterp class >> ctxFreeClear [
    <lisp: ''ctx-free-clear!''>
    <inline>
    ^Memory fill: (Lisp at: ''ctx-free'') words: self ctxFreeMax with: 0
  ]
  SysRtInterp class >> activate: m argc: argc closure: closure [
    <lisp: ''activate!''>
    <var: #c type: ''Oop''>
    <arg: #m type: ''Oop''>
    <arg: #closure type: ''Oop''>
    | base j nt n c caNext j2 |
    self profCounting ifTrue: [Lisp call: ''prof-call!'' with: m].
    base := (Lisp at: ''ip-sp'') - argc.
    Lisp at: ''ip-sp'' put: base - 1.
    self ctxSave.
    j := self oopAt: m i: self mJit.
    ((j bitAnd: 1) and: [j > 3]) ifTrue: [self ctxAtPut: m i: self mJit v: j - 2] ifFalse: [j > -1 ifTrue: [Lisp call: ''stjit-count!'' with: m with: j] ifFalse: [(Lisp at: ''opt-threshold'') ifTrue: [self optSample: m j: j]]].
    nt := (self methNargs: m) + (self methNtemps: m).
    n := (self cFixed + nt) + (self methStack: m).
    c := (0) as: ''Oop''.
    n < self ctxFreeMax ifTrue: [c := (Memory at: (Lisp at: ''ctx-free'') + (n * 8)) as: ''Oop''].
    c ifTrue: [caNext := self oopAt: c i: self cSender. Memory at: (Lisp at: ''ctx-free'') + (n * 8) put: (caNext = (Lisp at: ''st-nil'') ifTrue: [0] ifFalse: [caNext]). Memory at: c + 16 put: n << 8. Memory fill: c + (8 * (3 + self cFixed)) words: n - self cFixed with: (Lisp at: ''st-nil'')] ifFalse: [c := Lisp call: ''oop-alloc'' with: (Lisp at: ''cls-context'') with: self fmtPtr with: n].
    self ctxAtPut: c i: self cSender v: (Lisp at: ''ip-ctx'').
    self ctxAtPut: c i: self cPc v: (self stInt: 0).
    self ctxAtPut: c i: self cSp v: (self stInt: self cFixed + nt).
    self ctxAtPut: c i: self cMethod v: m.
    closure = (Lisp at: ''st-nil'') ifTrue: [self ctxAtPut: c i: self cRcv v: (self oopAt: (Lisp at: ''ip-ctx'') i: (Lisp at: ''ip-sp'')). self ctxAtPut: c i: self cOuter v: (Lisp at: ''st-nil'')] ifFalse: [self ctxAtPut: c i: self cRcv v: (self fwd: (self oopAt: closure i: 2)). self ctxAtPut: c i: self cOuter v: (self oopAt: closure i: 0)].
    argc ifTrue: [Memory copyTo: c + (8 * (3 + self cFixed)) from: (Lisp at: ''ip-ctx'') + (8 * (3 + base)) count: 8 * argc].
    Lisp at: ''ip-ctx'' put: c.
    Lisp at: ''ip-pc'' put: 0.
    Lisp at: ''ip-sp'' put: self cFixed + nt.
    c < (Lisp at: ''nur-lo'') ifTrue: [^self ctxCache].
    Lisp at: ''ip-code'' put: (self oopAt: m i: self mCode) + 24.
    Lisp at: ''ip-lits'' put: (self oopAt: m i: self mLits).
    j2 := self oopAt: m i: self mJit.
    j2 < -1 ifTrue: [Lisp call: ''stjit-enter!'' with: m] ifFalse: [j2 = -1 ifTrue: [self optDeadEnter: m]].
    (self stepping and: [(Lisp at: ''ip-proc'') = (Lisp at: ''step-proc'')]) ifTrue: [Lisp at: ''ip-code'' put: (Lisp at: ''step-trap''). ^0].
    ^0
  ]
  SysRtInterp class >> doReturn: v [
    <lisp: ''do-return!''>
    "contexte rendu à la liste des contextes libres (hors du tas) ; expéditeur écrit sans barrière, comme ctx-at-put!"
    <barrier>
    <arg: #v type: ''Oop''>
    | sender old meta n h m j |
    sender := self oopAt: (Lisp at: ''ip-ctx'') i: self cSender.
    old := (Lisp at: ''ip-ctx'').
    meta := Memory at: old + 16.
    ((meta bitAnd: self metaEscaped) = 0 and: [(sender ~= (Lisp at: ''st-nil'')) and: [(self stepping not) and: [((Memory at: old) = (Lisp at: ''cls-context'')) and: [(old >= (Lisp at: ''nur-lo'')) and: [(old < (Lisp at: ''nur-hi'')) and: [meta < (self ctxFreeMax << 8)]]]]]]) ifTrue: [n := meta >> 8. h := Memory at: (Lisp at: ''ctx-free'') + (n * 8). self ctxAtPut: old i: self cSender v: (h ifTrue: [h as: ''Oop''] ifFalse: [(Lisp at: ''st-nil'')]). Memory at: (Lisp at: ''ctx-free'') + (n * 8) put: old] ifFalse: [Lisp call: ''probe-context-refused!'' with: old with: meta. self ctxAtPut: old i: self cSender v: (Lisp at: ''st-nil'')].
    sender ~= (Lisp at: ''st-nil'') ifTrue: [Lisp at: ''ip-ctx'' put: sender. Lisp at: ''ip-pc'' put: (self intVal: (self oopAt: sender i: self cPc)). Lisp at: ''ip-sp'' put: (self intVal: (self oopAt: sender i: self cSp)). sender < (Lisp at: ''nur-lo'') ifTrue: [self ctxCache] ifFalse: [m := self oopAt: sender i: self cMethod. Lisp at: ''ip-code'' put: (self oopAt: m i: self mCode) + 24. Lisp at: ''ip-lits'' put: (self oopAt: m i: self mLits). j := self oopAt: m i: self mJit. j < -1 ifTrue: [Lisp call: ''stjit-enter!'' with: m] ifFalse: [j = -1 ifTrue: [self optDeadEnter: m]]. (self stepping and: [(Lisp at: ''ip-proc'') = (Lisp at: ''step-proc'')]) ifTrue: [Lisp at: ''ip-code'' put: (Lisp at: ''step-trap'')]]. self push: v. ^0].
    (Lisp call: ''proc-main?'') ifTrue: [^1].
    Lisp call: ''proc-finish-current!''.
    ^0
  ]
  SysRtInterp class >> doPrim: n argc: argc [
    <lisp: ''do-prim!''>
    | rcv blk |
    (n >= self primBlockValue and: [n <= (self primBlockValue + 4)]) ifTrue: [rcv := self oopAt: (Lisp at: ''ip-ctx'') i: (Lisp at: ''ip-sp'') - (argc + 1). blk := self oopAt: rcv i: 1. ((self isFrozen: blk) and: [((self oopClass: blk) = (Lisp at: ''cls-method'')) and: [argc = (self methNargs: blk)]]) ifTrue: [self activate: blk argc: argc closure: rcv. ^1]. ^0].
    ^Lisp call: ''run-prim-dispatch!'' with: n with: argc
  ]
  SysRtInterp class >> sendDnu: sel argc: argc rcv: rcv [
    <lisp: ''send-dnu!''>
    <arg: #rcv type: ''Oop''>
    <arg: #sel type: ''Oop''>
    ((self isPtr: rcv) and: [((self oopClass: rcv) = (Lisp at: ''cls-block'')) and: [((self oopAt: rcv i: 3) = sel) and: [argc = (self methNargs: (self oopAt: rcv i: 1))]]]) ifTrue: [^self activate: (self oopAt: rcv i: 1) argc: argc closure: rcv].
    (Lisp call: ''proxy?'' with: rcv) ifTrue: [^Lisp call: ''proxy-send!'' with: sel with: argc with: rcv].
    ^self sendDnuMessage: sel argc: argc rcv: rcv
  ]
  SysRtInterp class >> sendDnuMessage: sel argc: argc rcv: rcv [
    <lisp: ''send-dnu-message!''>
    <arg: #sel type: ''Oop''>
    <arg: #rcv type: ''Oop''>
    | dsel mc args msg i |
    dsel := Lisp call: ''st-symbol'' with: ''doesNotUnderstand:''.
    mc := Lisp call: ''find-class'' with: ''Message''.
    (mc ~= 0 and: [Lisp call: ''lookup'' with: (self oopClass: rcv) with: dsel]) ifTrue: [args := Lisp call: ''array-new'' with: argc. msg := Lisp call: ''new-instance'' with: mc. i := 0. [i < argc] whileTrue: [self ctxAtPut: args i: i v: (self arg: argc i: i + 1). i := i + 1]. self ctxAtPut: msg i: 0 v: sel. self ctxAtPut: msg i: 1 v: args. Lisp at: ''ip-sp'' put: (Lisp at: ''ip-sp'') - argc. self push: msg. ^self send: dsel argc: 1 super: 0].
    ^self dnu: sel rcv: rcv
  ]
  SysRtInterp class >> quickConstValue: m k: k [
    <lisp: ''quick-const-value''>
    <returns: ''Oop''>
    <arg: #m type: ''Oop''>
    k = 0 ifTrue: [^(Lisp at: ''st-nil'')].
    k = 1 ifTrue: [^(Lisp at: ''st-true'')].
    k = 2 ifTrue: [^(Lisp at: ''st-false'')].
    ^self oopAt: (self methLits: m) i: k - 3
  ]
  SysRtInterp class >> quick: p argc: argc rcv: rcv m: m [
    <lisp: ''quick!''>
    <arg: #rcv type: ''Oop''>
    <arg: #m type: ''Oop''>
    p = self quickSelf ifTrue: [^self primReturn: argc v: rcv].
    p > self quickSetter ifTrue: [^self primReturn: argc v: (self oopAt: rcv i: self quickGetter - p)].
    p <= self quickConst ifTrue: [^self primReturn: argc v: (self quickConstValue: m k: self quickConst - p)].
    "(#337 : receveur gelé : la méthode s''exécute, son STORE_IVAR envoie attemptToAssign:withIndex:)"
    ((Memory at: rcv + 16) bitAnd: 8) ifTrue: [^self activate: m argc: argc closure: (Lisp at: ''st-nil'')].
    self barrier: rcv.
    self oopAtPut: rcv i: self quickSetter - p v: (self oopAt: (Lisp at: ''ip-ctx'') i: (Lisp at: ''ip-sp'') - 1).
    ^self primReturn: argc v: rcv
  ]
  SysRtInterp class >> send: sel argc: argc super: super2 [
    <lisp: ''send!''>
    <var: #m type: ''Oop''>
    <arg: #sel type: ''Oop''>
    | rcv cls e h m p |
    rcv := self oopAt: (Lisp at: ''ip-ctx'') i: (Lisp at: ''ip-sp'') - (argc + 1).
    cls := super2 ifTrue: [Lisp call: ''class-super'' with: (self methOwner: (self curMethod))] ifFalse: [self oopClass: rcv].
    e := (Lisp at: ''mc-data'') + ((((cls bitXor: sel) >> 4) bitAnd: (self mcSize - 1)) << 5).
    m := ((Memory at: e) = cls and: [((Memory at: e + 8) = sel) and: [(Memory at: e + 24) = (Lisp at: ''mc-epoch'')]]) ifTrue: [(Memory at: e + 16) as: ''Oop''] ifFalse: [h := Lisp call: ''mc-probe'' with: cls with: sel. h ifTrue: [h as: ''Oop''] ifFalse: [(Lisp call: ''lookup'' with: cls with: sel) as: ''Oop'']].
    m = 0 ifTrue: [^self sendDnu: sel argc: argc rcv: rcv].
    m = -1 ifTrue: [self fwdFixStack: argc + 1. ^self send: sel argc: argc super: super2].
    p := self methPrim: m.
    p = 0 ifTrue: [^self activate: m argc: argc closure: (Lisp at: ''st-nil'')].
    p < 0 ifTrue: [self profCounting ifTrue: [Lisp call: ''prof-call!'' with: m]. ^self quick: p argc: argc rcv: rcv m: m].
    Lisp at: ''prim-method'' put: m.
    (self profCounting ifTrue: [Lisp call: ''prof-prim!'' with: m with: p with: argc] ifFalse: [self doPrim: p argc: argc]) ifTrue: [^0].
    ^Lisp call: ''prim-failed!'' with: argc
  ]
  SysRtInterp class >> fwdFixStack: n [
    <lisp: ''fwd-fix-stack!''>
    | k v |
    k := 1.
    [k <= n] whileTrue: [v := self oopAt: (Lisp at: ''ip-ctx'') i: (Lisp at: ''ip-sp'') - k. (self isFwdReplaced: v) ifTrue: [self ctxAtPut: (Lisp at: ''ip-ctx'') i: (Lisp at: ''ip-sp'') - k v: (Lisp call: ''fwd-chase'' with: v)]. k := k + 1]
  ]
  SysRtInterp class >> outerCtx: d [
    <lisp: ''outer-ctx''>
    <inline>
    <returns: ''Oop''>
    | d2 c |
    d2 := d.
    c := (Lisp at: ''ip-ctx'').
    [d2 > 0] whileTrue: [c := self oopAt: c i: self cOuter. d2 := d2 - 1].
    ^c
  ]
  SysRtInterp class >> replColor: code [
    <lisp: ''repl-color!''>
    (Lisp at: ''repl-mode'') ifTrue: [Lisp call: ''st-putc'' with: 27. Lisp call: ''st-puts'' with: ''[''. Lisp call: ''st-puts'' with: code. ^Lisp call: ''st-puts'' with: ''m''].
    ^0
  ]
  SysRtInterp class >> stAbort: v [
    <lisp: ''st-abort!''>
    <inline>
    Lisp at: ''st-abort'' put: v.
    Lisp at: ''run-done'' put: 1.
    Lisp at: ''run-break'' put: 1
  ]
  SysRtInterp class >> opHPushSelf [
    <lisp: ''op-h-push-self''>
    ^self push: (self curRcv)
  ]
  SysRtInterp class >> opHPushNil [
    <lisp: ''op-h-push-nil''>
    ^self push: (Lisp at: ''st-nil'')
  ]
  SysRtInterp class >> opHPushTrue [
    <lisp: ''op-h-push-true''>
    ^self push: (Lisp at: ''st-true'')
  ]
  SysRtInterp class >> opHPushFalse [
    <lisp: ''op-h-push-false''>
    ^self push: (Lisp at: ''st-false'')
  ]
  SysRtInterp class >> opHPushLit [
    <lisp: ''op-h-push-lit''>
    ^self push: (self curLit: (self fetch))
  ]
  SysRtInterp class >> opHPushTemp [
    <lisp: ''op-h-push-temp''>
    ^self push: (self oopAt: (Lisp at: ''ip-ctx'') i: self cFixed + (self fetch))
  ]
  SysRtInterp class >> opHPushIvar [
    <lisp: ''op-h-push-ivar''>
    ^self push: (self oopAt: (self curRcv) i: (self fetch))
  ]
  SysRtInterp class >> opHPushGlobal [
    <lisp: ''op-h-push-global''>
    ^self push: (self oopAt: (self curLit: (self fetch)) i: 1)
  ]
  SysRtInterp class >> opHPushOuter [
    <lisp: ''op-h-push-outer''>
    | d |
    d := self fetch.
    ^self push: (self oopAt: (self outerCtx: d) i: self cFixed + (self fetch))
  ]
  SysRtInterp class >> opHStoreTemp [
    <lisp: ''op-h-store-temp''>
    ^self ctxAtPut: (Lisp at: ''ip-ctx'') i: self cFixed + (self fetch) v: (self top)
  ]
  SysRtInterp class >> opHStoreIvar [
    <lisp: ''op-h-store-ivar''>
    | o i |
    o := self curRcv.
    i := self fetch.
    ((Memory at: o + 16) bitAnd: 8) ifTrue: [^self attemptToAssign: o index: i + 1].
    self barrier: o.
    ^self oopAtPut: o i: i v: (self top)
  ]
  "(#337) écriture refusée d''un objet gelé : la valeur au sommet devient le résultat de
   o attemptToAssign: valeur withIndex: i (ModificationForbidden, reprenable) ; ip-pc est déjà après
   l''instruction, qui laisse sa valeur sur la pile : rien d''autre à défaire"
  SysRtInterp class >> attemptToAssign: o index: i [
    <lisp: ''attempt-to-assign!''>
    <arg: #o type: ''Oop''>
    <var: #v type: ''Oop''>
    | v |
    v := self pop.
    self push: o.
    self push: v.
    self push: (self stInt: i).
    Lisp call: ''gc-check!''.
    ^self send: (Lisp call: ''st-symbol'' with: ''attemptToAssign:withIndex:'') argc: 2 super: 0
  ]
  SysRtInterp class >> opHStoreGlobal [
    <lisp: ''op-h-store-global''>
    "(#337 : l''association d''une globale gelée au scellé refuse l''écriture, comme STORE_IVAR)"
    <var: #a type: ''Oop''>
    | a |
    a := self curLit: (self fetch).
    ((Memory at: a + 16) bitAnd: 8) ifTrue: [^self attemptToAssign: a index: 2].
    ^self oopAtPut: a i: 1 v: (self top)
  ]
  SysRtInterp class >> opHStoreOuter [
    <lisp: ''op-h-store-outer''>
    <var: #o type: ''Oop''>
    | d o |
    d := self fetch.
    o := self outerCtx: d.
    self ctxAtPut: o i: self cFixed + (self fetch) v: (self top).
    ^Lisp call: ''ctx-touch!'' with: o
  ]
  SysRtInterp class >> opHPop [
    <lisp: ''op-h-pop''>
    Lisp at: ''ip-sp'' put: (Lisp at: ''ip-sp'') - 1
  ]
  SysRtInterp class >> opHDup [
    <lisp: ''op-h-dup''>
    ^self push: (self top)
  ]
  SysRtInterp class >> opHSend [
    <lisp: ''op-h-send''>
    | sel |
    Lisp call: ''gc-check!''.
    sel := self curLit: (self fetch).
    ^self send: sel argc: (self fetch) super: 0
  ]
  SysRtInterp class >> opHSuperSend [
    <lisp: ''op-h-super-send''>
    | sel |
    Lisp call: ''gc-check!''.
    sel := self curLit: (self fetch).
    ^self send: sel argc: (self fetch) super: 1
  ]
  SysRtInterp class >> opHReturnTop [
    <lisp: ''op-h-return-top''>
    ^Lisp call: ''finish-return!'' with: (self pop)
  ]
  SysRtInterp class >> opHReturnSelf [
    <lisp: ''op-h-return-self''>
    ^Lisp call: ''finish-return!'' with: (self curRcv)
  ]
  SysRtInterp class >> opHJump [
    <lisp: ''op-h-jump''>
    | t |
    t := self fetch16.
    t < (Lisp at: ''ip-pc'') ifTrue: [Lisp call: ''stjit-loop!''].
    Lisp at: ''ip-pc'' put: t
  ]
  SysRtInterp class >> opHJumpFalse [
    <lisp: ''op-h-jump-false''>
    | target v |
    target := self fetch16.
    v := self pop.
    v = (Lisp at: ''st-false'') ifTrue: [Lisp at: ''ip-pc'' put: target. ^0].
    v ~= (Lisp at: ''st-true'') ifTrue: [^self mustBeBoolean: v pc: (Lisp at: ''ip-pc'') - 3].
    ^0
  ]
  SysRtInterp class >> opHJumpTrue [
    <lisp: ''op-h-jump-true''>
    | target v |
    target := self fetch16.
    v := self pop.
    v = (Lisp at: ''st-true'') ifTrue: [Lisp at: ''ip-pc'' put: target. ^0].
    v ~= (Lisp at: ''st-false'') ifTrue: [^self mustBeBoolean: v pc: (Lisp at: ''ip-pc'') - 3].
    ^0
  ]
  SysRtInterp class >> mustBeBoolean: v pc: pc [
    <lisp: ''must-be-boolean!''>
    <inline>
    <arg: #v type: ''Oop''>
    Lisp at: ''ip-pc'' put: pc.
    self push: v.
    Lisp call: ''gc-check!''.
    ^self send: (Lisp call: ''st-symbol'' with: ''mustBeBoolean'') argc: 0 super: 0
  ]
  SysRtInterp class >> opHPushBlock [
    <lisp: ''op-h-push-block''>
    | c |
    Lisp call: ''gc-check!''.
    self ctxEscape: (Lisp at: ''ip-ctx'').
    c := Lisp call: ''oop-alloc'' with: (Lisp at: ''cls-block'') with: self fmtPtr with: 4.
    self ctxAtPut: c i: 0 v: (Lisp at: ''ip-ctx'').
    self ctxAtPut: c i: 1 v: (self curLit: (self fetch)).
    self ctxAtPut: c i: 2 v: (self curRcv).
    ^self push: c
  ]
  SysRtInterp class >> opHIrqReturn [
    <lisp: ''op-h-irq-return''>
    ^Lisp call: ''st-irq-return!''
  ]
  SysRtInterp class >> opHDiscardReturn [
    <lisp: ''op-h-discard-return''>
    | sender |
    sender := self oopAt: (Lisp at: ''ip-ctx'') i: self cSender.
    self ctxAtPut: (Lisp at: ''ip-ctx'') i: self cSender v: (Lisp at: ''st-nil'').
    ^self ctxLoad: sender
  ]
  SysRtInterp class >> opHBad [
    <lisp: ''op-h-bad''>
    ^self stFail: ''bad bytecode''
  ]
  SysRtInterp class >> isUnwindFrame: c [
    <lisp: ''unwind-frame?''>
    <inline>
    <arg: #c type: ''Oop''>
    | m p |
    m := self oopAt: c i: self cMethod.
    ^m = (Lisp at: ''st-irq-method'') or: [p := self oopAt: m i: self mPrim. p = (self stInt: 123) or: [p = (self stInt: 124)]]
  ]
  SysRtInterp class >> opHReturnHome [
    <lisp: ''op-h-return-home''>
    | home c slow v |
    Lisp call: ''gc-check!''.
    home := (Lisp at: ''ip-ctx'').
    c := (Lisp at: ''ip-ctx'').
    slow := 0.
    [(self oopAt: home i: self cOuter) ~= (Lisp at: ''st-nil'')] whileTrue: [home := self oopAt: home i: self cOuter].
    [c ~= home and: [c ~= (Lisp at: ''st-nil'')]] whileTrue: [(self isUnwindFrame: c) ifTrue: [slow := 1]. c := self oopAt: c i: self cSender].
    c = (Lisp at: ''st-nil'') ifTrue: [^self returnHomeSend: (Lisp at: ''ip-ctx'') name: ''cannotReturn:''].
    slow ifTrue: [^self returnHomeSend: home name: ''nonLocalReturn:''].
    v := self pop.
    Lisp at: ''ip-ctx'' put: home.
    self ctxCache.
    ^Lisp call: ''finish-return!'' with: v
  ]
  SysRtInterp class >> returnHomeSend: rcv name: name [
    <lisp: ''return-home-send!''>
    <var: #v type: ''Oop''>
    <arg: #rcv type: ''Oop''>
    | v |
    self ctxEscapeChain: (Lisp at: ''ip-ctx'').
    v := self pop.
    self push: rcv.
    self push: v.
    ^self send: (Lisp call: ''st-symbol'' with: name) argc: 1 super: 0
  ]
  SysRtInterp class >> arithFast: k a: a b: b [
    <lisp: ''arith-fast''>
    <returns: ''Oop''>
    | r r2 |
    k = 0 ifTrue: [r := a + b. (self isFitsInt: r) ifTrue: [^self stInt: r]. ^(0) as: ''Oop''].
    k = 1 ifTrue: [r2 := a - b. (self isFitsInt: r2) ifTrue: [^self stInt: r2]. ^(0) as: ''Oop''].
    k = 2 ifTrue: [^self stBool: a < b].
    k = 3 ifTrue: [^self stBool: a > b].
    k = 4 ifTrue: [^self stBool: a <= b].
    k = 5 ifTrue: [^self stBool: a >= b].
    k = 6 ifTrue: [^self stBool: a = b].
    k = 7 ifTrue: [^self stBool: a ~= b].
    k = 8 ifTrue: [^(Lisp call: ''int-mul'' with: a with: b) as: ''Oop''].
    ^(0) as: ''Oop''
  ]
  SysRtInterp class >> opHSendArith [
    <lisp: ''op-h-send-arith''>
    <var: #r type: ''Oop''>
    | lit k a b r |
    lit := self fetch.
    k := self fetch.
    a := self oopAt: (Lisp at: ''ip-ctx'') i: (Lisp at: ''ip-sp'') - 2.
    b := self oopAt: (Lisp at: ''ip-ctx'') i: (Lisp at: ''ip-sp'') - 1.
    r := k = 9 ifTrue: [self stBool: (a = b or: [(Lisp at: ''fwd-live'') and: [Lisp call: ''fwd-same?'' with: a with: b]])] ifFalse: [((self isInt: a) and: [self isInt: b]) ifTrue: [self arithFast: k a: (self intVal: a) b: (self intVal: b)] ifFalse: [0 as: ''Oop'']].
    r ifTrue: [Lisp at: ''ip-sp'' put: (Lisp at: ''ip-sp'') - 1. ^self ctxAtPut: (Lisp at: ''ip-ctx'') i: (Lisp at: ''ip-sp'') - 1 v: r].
    Lisp call: ''gc-check!''.
    ^self send: (self curLit: lit) argc: 1 super: 0
  ]
  SysRtInterp class >> isSpHit: e cls: cls sel: sel [
    <lisp: ''sp-hit?''>
    <inline>
    <arg: #cls type: ''Oop''>
    <arg: #sel type: ''Oop''>
    ^(Memory at: e) = cls and: [((Memory at: e + 8) = sel) and: [(Memory at: e + 24) = (Lisp at: ''mc-epoch'')]]
  ]
  SysRtInterp class >> specialForward: m argc: argc [
    <lisp: ''special-forward''>
    <returns: ''Oop''>
    <arg: #m type: ''Oop''>
    | code n ok i p len |
    code := self methCode: m.
    n := 5 + (2 * argc).
    ok := 1.
    i := 0.
    p := 1 + (2 * argc).
    len := self oopSize: code.
    (len < n or: [(len > (n + 1)) or: [(self oopByteAt: code i: 0) ~= self opPushSelf]]) ifTrue: [ok := 0].
    [ok and: [i < argc]] whileTrue: [((self oopByteAt: code i: 1 + (2 * i)) ~= self opPushTemp or: [(self oopByteAt: code i: 2 + (2 * i)) ~= i]) ifTrue: [ok := 0]. i := i + 1].
    (ok and: [((self oopByteAt: code i: p) = self opSend or: [(self oopByteAt: code i: p) = self opSendSpecial]) and: [((self oopByteAt: code i: p + 2) = argc) and: [(self oopByteAt: code i: p + 3) = self opReturnTop]]]) ifTrue: [^Lisp call: ''meth-lit'' with: m with: (self oopByteAt: code i: p + 1)].
    ^(0) as: ''Oop''
  ]
  SysRtInterp class >> specialPrim: cls sel: sel argc: argc [
    <lisp: ''special-prim''>
    <arg: #cls type: ''Oop''>
    <arg: #sel type: ''Oop''>
    | m r k p s |
    m := Lisp call: ''lookup'' with: cls with: sel.
    r := -1.
    k := 0.
    [r < 0] whileTrue: [(m <= 0 or: [(k > 3) or: [(self methNargs: m) ~= argc]]) ifTrue: [r := 0] ifFalse: [p := self methPrim: m. p > 0 ifTrue: [r := p <= 24 ifTrue: [p] ifFalse: [0]] ifFalse: [p < 0 ifTrue: [r := 0] ifFalse: [s := self specialForward: m argc: argc. s ifTrue: [m := Lisp call: ''lookup'' with: cls with: s. k := k + 1] ifFalse: [r := 0]]]]].
    ^r
  ]
  SysRtInterp class >> specialCached: cls sel: sel argc: argc [
    <lisp: ''special-cached''>
    "cache des envois spéciaux, hors du tas : vidé par la collecte mineure s''''il désigne un objet jeune (mc-young)"
    <barrier>
    <arg: #cls type: ''Oop''>
    <arg: #sel type: ''Oop''>
    | e p |
    e := (Lisp at: ''sp-cache'') + ((((cls bitXor: sel) >> 4) bitAnd: (self spCacheSize - 1)) << 6).
    (self isSpHit: e cls: cls sel: sel) ifTrue: [^Memory at: e + 16].
    (self isSpHit: e + 32 cls: cls sel: sel) ifTrue: [^Memory at: e + 48].
    p := self specialPrim: cls sel: sel argc: argc.
    ((self isYoung: cls) or: [self isYoung: sel]) ifTrue: [Lisp at: ''mc-young'' put: 1].
    Memory copyTo: e + 32 from: e count: 32.
    Memory at: e put: cls.
    Memory at: e + 8 put: sel.
    Memory at: e + 16 put: p.
    Memory at: e + 24 put: (Lisp at: ''mc-epoch'').
    ^p
  ]
  SysRtInterp class >> specialFast: lit argc: argc [
    <lisp: ''special-fast!''>
    | p |
    (self profCounting or: [self stepping or: [(Lisp at: ''fwd-live'')]]) ifTrue: [^0].
    p := self specialCached: (self oopClass: (self oopAt: (Lisp at: ''ip-ctx'') i: (Lisp at: ''ip-sp'') - (argc + 1))) sel: (self curLit: lit) argc: argc.
    p ifTrue: [^Lisp call: ''run-prim!'' with: p with: argc].
    ^0
  ]
  SysRtInterp class >> opHSendSpecial [
    <lisp: ''op-h-send-special''>
    | lit argc |
    lit := self fetch.
    argc := self fetch.
    (self specialFast: lit argc: argc) not ifTrue: [Lisp call: ''gc-check!''. ^self send: (self curLit: lit) argc: argc super: 0].
    ^0
  ]
  SysRtInterp class >> opHTestClass [
    <lisp: ''op-h-test-class''>
    ^self push: (self stBool: (self oopClass: (self top)) = (self curLit: (self fetch)))
  ]
  SysRtInterp class >> opHPushIvarOf [
    <lisp: ''op-h-push-ivar-of''>
    | t |
    t := self fetch.
    ^self push: (self optIvarAt: (self oopAt: (Lisp at: ''ip-ctx'') i: self cFixed + t) i: (self fetch))
  ]
  SysRtInterp class >> opHStoreIvarOf [
    <lisp: ''op-h-store-ivar-of''>
    | t |
    t := self fetch.
    ^self optIvarAtPut: (self oopAt: (Lisp at: ''ip-ctx'') i: self cFixed + t) i: (self fetch) v: (self top)
  ]
  SysRtInterp class >> opHPushContext [
    <lisp: ''op-h-push-context''>
    self ctxEscapeChain: (Lisp at: ''ip-ctx'').
    ^self push: (Lisp at: ''ip-ctx'')
  ]
  SysRtInterp class >> opTableInit [
    <lisp: ''op-table-init!''>
    | i |
    Lisp at: ''op-table'' put: (SysRtBase malloc: 8 * 256).
    i := 0.
    [i < 256] whileTrue: [Memory at: (Lisp at: ''op-table'') + (i * 8) put: #opHBad. i := i + 1].
    Memory at: (Lisp at: ''op-table'') + (self opPushSelf * 8) put: #opHPushSelf.
    Memory at: (Lisp at: ''op-table'') + (self opPushNil * 8) put: #opHPushNil.
    Memory at: (Lisp at: ''op-table'') + (self opPushTrue * 8) put: #opHPushTrue.
    Memory at: (Lisp at: ''op-table'') + (self opPushFalse * 8) put: #opHPushFalse.
    Memory at: (Lisp at: ''op-table'') + (self opPushLit * 8) put: #opHPushLit.
    Memory at: (Lisp at: ''op-table'') + (self opPushTemp * 8) put: #opHPushTemp.
    Memory at: (Lisp at: ''op-table'') + (self opPushIvar * 8) put: #opHPushIvar.
    Memory at: (Lisp at: ''op-table'') + (self opPushGlobal * 8) put: #opHPushGlobal.
    Memory at: (Lisp at: ''op-table'') + (self opPushOuter * 8) put: #opHPushOuter.
    Memory at: (Lisp at: ''op-table'') + (self opStoreTemp * 8) put: #opHStoreTemp.
    Memory at: (Lisp at: ''op-table'') + (self opStoreIvar * 8) put: #opHStoreIvar.
    Memory at: (Lisp at: ''op-table'') + (self opStoreGlobal * 8) put: #opHStoreGlobal.
    Memory at: (Lisp at: ''op-table'') + (self opStoreOuter * 8) put: #opHStoreOuter.
    Memory at: (Lisp at: ''op-table'') + (self opPop * 8) put: #opHPop.
    Memory at: (Lisp at: ''op-table'') + (self opDup * 8) put: #opHDup.
    Memory at: (Lisp at: ''op-table'') + (self opSend * 8) put: #opHSend.
    Memory at: (Lisp at: ''op-table'') + (self opSuperSend * 8) put: #opHSuperSend.
    Memory at: (Lisp at: ''op-table'') + (self opReturnTop * 8) put: #opHReturnTop.
    Memory at: (Lisp at: ''op-table'') + (self opReturnSelf * 8) put: #opHReturnSelf.
    Memory at: (Lisp at: ''op-table'') + (self opBlockReturn * 8) put: #opHReturnTop.
    Memory at: (Lisp at: ''op-table'') + (self opJump * 8) put: #opHJump.
    Memory at: (Lisp at: ''op-table'') + (self opJumpFalse * 8) put: #opHJumpFalse.
    Memory at: (Lisp at: ''op-table'') + (self opJumpTrue * 8) put: #opHJumpTrue.
    Memory at: (Lisp at: ''op-table'') + (self opPushBlock * 8) put: #opHPushBlock.
    Memory at: (Lisp at: ''op-table'') + (self opIrqReturn * 8) put: #opHIrqReturn.
    Memory at: (Lisp at: ''op-table'') + (self opDiscardReturn * 8) put: #opHDiscardReturn.
    Memory at: (Lisp at: ''op-table'') + (self opSendArith * 8) put: #opHSendArith.
    Memory at: (Lisp at: ''op-table'') + (self opReturnHome * 8) put: #opHReturnHome.
    Memory at: (Lisp at: ''op-table'') + (self opSendSpecial * 8) put: #opHSendSpecial.
    Memory at: (Lisp at: ''op-table'') + (self opTestClass * 8) put: #opHTestClass.
    Memory at: (Lisp at: ''op-table'') + (self opPushIvarOf * 8) put: #opHPushIvarOf.
    Memory at: (Lisp at: ''op-table'') + (self opStoreIvarOf * 8) put: #opHStoreIvarOf.
    Memory at: (Lisp at: ''op-table'') + (self opPushContext * 8) put: #opHPushContext.
    ^Memory at: (Lisp at: ''op-table'') + (self opIntArith * 8) put: #opHSendArith
  ]
  SysRtInterp class >> runRetune [
    <lisp: ''run-retune!''>
    <inline>
    Lisp at: ''run-break'' put: 1
  ]
  SysRtInterp class >> opHook [
    <lisp: ''op-hook!''>
    <inline>
    Lisp at: ''op-hooked'' put: 1.
    ^self runRetune
  ]
  SysRtInterp class >> specialInline: s p: p ctx: ctx code: code [
    <lisp: ''special-inline!''>
    | k a b r |
    k := Memory u8At: p + 2.
    a := 0 as: ''Oop''.
    b := 0 as: ''Oop''.
    r := 0.
    a := (Memory at: s - (8 * (k + 1))) as: ''Oop''.
    a := (self isImm: a) ifTrue: [(self isInt: a) ifTrue: [(Lisp at: ''cls-smallint'')] ifFalse: [(Lisp at: ''cls-smallfloat'')]] ifFalse: [(Memory at: a) as: ''Oop''].
    b := (Memory at: (Lisp at: ''ip-lits'') + (8 * ((Memory u8At: p + 1) + 3))) as: ''Oop''.
    r := (Lisp at: ''sp-cache'') + ((((a bitXor: b) >> 4) bitAnd: (self spCacheSize - 1)) << 6).
    r := (self isSpHit: r cls: a sel: b) ifTrue: [Memory at: r + 16] ifFalse: [(self isSpHit: r + 32 cls: a sel: b) ifTrue: [Memory at: r + 48] ifFalse: [-1]].
    (self profCounting or: [self stepping or: [(Lisp at: ''fwd-live'')]]) ifTrue: [r := -1].
    r > 0 ifTrue: [Lisp at: ''ip-pc'' put: p - code. Lisp at: ''ip-sp'' put: ((s - ctx) >> 3) - 3. (Lisp call: ''run-prim-fast!'' with: r with: k) ifTrue: [^ctx + (8 * ((Lisp at: ''ip-sp'') + 3))]. ^-1].
    ^r
  ]
  SysRtInterp class >> runFast [
    <lisp: ''run-fast!''>
    "pile du contexte actif, écrite sans barrière comme ctx-at-put! (un contexte ancien actif reste mémorisé)"
    "registres en mots : p (bytecode), s (sommet de la pile), code, et ctx, relu après chaque gestionnaire
     (run-slow) : comme le Lisp, rien n''y est gardé à travers un point sûr"
    <barrier>
    | p s ctx code a b k r fn fn2 fn3 fn4 |
    p := ((Lisp at: ''ip-code'') as: ''Word'') + (Lisp at: ''ip-pc'').
    s := ((Lisp at: ''ip-ctx'') as: ''Word'') + (8 * ((Lisp at: ''ip-sp'') + 3)).
    ctx := (Lisp at: ''ip-ctx'') as: ''Word''.
    code := (Lisp at: ''ip-code'') as: ''Word''.
    a := 0.
    b := 0.
    k := 0.
    r := 0.
    [1] whileTrue: [(Memory u8At: p) caseOf: {[0] -> [Memory at: s put: (Memory at: ctx + (8 * (self cRcv + 3))). s := s + 8. p := p + 1]. [1] -> [Memory at: s put: (Lisp at: ''st-nil''). s := s + 8. p := p + 1]. [2] -> [Memory at: s put: (Lisp at: ''st-true''). s := s + 8. p := p + 1]. [3] -> [Memory at: s put: (Lisp at: ''st-false''). s := s + 8. p := p + 1]. [4] -> [Memory at: s put: (Memory at: (Lisp at: ''ip-lits'') + (8 * ((Memory u8At: p + 1) + 3))). s := s + 8. p := p + 2]. [5] -> [Memory at: s put: (Memory at: ctx + (8 * ((Memory u8At: p + 1) + (self cFixed + 3)))). s := s + 8. p := p + 2]. [6] -> [Memory at: s put: (Memory at: (Memory at: ctx + (8 * (self cRcv + 3))) + (8 * ((Memory u8At: p + 1) + 3))). s := s + 8. p := p + 2]. [7] -> [Memory at: s put: (Memory at: (Memory at: (Lisp at: ''ip-lits'') + (8 * ((Memory u8At: p + 1) + 3))) + 32). s := s + 8. p := p + 2]. [8] -> [a := ctx. k := Memory u8At: p + 1. [k] whileTrue: [a := (Memory at: a + (8 * (self cOuter + 3))). k := k - 1]. Memory at: s put: (Memory at: a + (8 * ((Memory u8At: p + 2) + (self cFixed + 3)))). s := s + 8. p := p + 3]. [9] -> [Memory at: ctx + (8 * ((Memory u8At: p + 1) + (self cFixed + 3))) put: (Memory at: s - 8). p := p + 2]. [10] -> [a := (Memory at: ctx + (8 * (self cRcv + 3))). ((Memory at: a + 16) bitAnd: 72) ifTrue: [Lisp at: ''ip-pc'' put: p - code. Lisp at: ''ip-sp'' put: ((s - ctx) >> 3) - 3. fn := Memory at: (Lisp at: ''op-table'') + ((self fetch) * 8). fn value. (Lisp at: ''run-break'') ifTrue: [^0]. Sys enableInterrupts. Sys disableInterrupts. ctx := (Lisp at: ''ip-ctx'') as: ''Word''. code := (Lisp at: ''ip-code'') as: ''Word''. p := code + (Lisp at: ''ip-pc''). s := ctx + (8 * ((Lisp at: ''ip-sp'') + 3))] ifFalse: [self oopAtPut: (a as: ''Oop'') i: (Memory u8At: p + 1) v: ((Memory at: s - 8) as: ''Oop''). p := p + 2]]. [13] -> [s := s - 8. p := p + 1]. [14] -> [Memory at: s put: (Memory at: s - 8). s := s + 8. p := p + 1]. [20] -> [a := code + (Memory u16At: p + 1). a < (p + 3) ifTrue: [p := a. Lisp at: ''ip-pc'' put: p - code. Lisp at: ''ip-sp'' put: ((s - ctx) >> 3) - 3. Lisp call: ''stjit-loop!''. (Lisp at: ''run-break'') ifTrue: [^0]. Sys enableInterrupts. Sys disableInterrupts. ctx := (Lisp at: ''ip-ctx'') as: ''Word''. code := (Lisp at: ''ip-code'') as: ''Word''. p := code + (Lisp at: ''ip-pc''). s := ctx + (8 * ((Lisp at: ''ip-sp'') + 3))] ifFalse: [p := a]]. [21] -> [s := s - 8. a := (Memory at: s). a = (Lisp at: ''st-false'') ifTrue: [b := code + (Memory u16At: p + 1). b < (p + 3) ifTrue: [p := b. Lisp at: ''ip-pc'' put: p - code. Lisp at: ''ip-sp'' put: ((s - ctx) >> 3) - 3. 0. (Lisp at: ''run-break'') ifTrue: [^0]. Sys enableInterrupts. Sys disableInterrupts. ctx := (Lisp at: ''ip-ctx'') as: ''Word''. code := (Lisp at: ''ip-code'') as: ''Word''. p := code + (Lisp at: ''ip-pc''). s := ctx + (8 * ((Lisp at: ''ip-sp'') + 3))] ifFalse: [p := b]] ifFalse: [a = (Lisp at: ''st-true'') ifTrue: [p := p + 3] ifFalse: [Lisp at: ''ip-pc'' put: p - code. Lisp at: ''ip-sp'' put: ((s - ctx) >> 3) - 3. self mustBeBoolean: (a as: ''Oop'') pc: p - code. (Lisp at: ''run-break'') ifTrue: [^0]. Sys enableInterrupts. Sys disableInterrupts. ctx := (Lisp at: ''ip-ctx'') as: ''Word''. code := (Lisp at: ''ip-code'') as: ''Word''. p := code + (Lisp at: ''ip-pc''). s := ctx + (8 * ((Lisp at: ''ip-sp'') + 3))]]]. [22] -> [s := s - 8. a := (Memory at: s). a = (Lisp at: ''st-true'') ifTrue: [b := code + (Memory u16At: p + 1). b < (p + 3) ifTrue: [p := b. Lisp at: ''ip-pc'' put: p - code. Lisp at: ''ip-sp'' put: ((s - ctx) >> 3) - 3. 0. (Lisp at: ''run-break'') ifTrue: [^0]. Sys enableInterrupts. Sys disableInterrupts. ctx := (Lisp at: ''ip-ctx'') as: ''Word''. code := (Lisp at: ''ip-code'') as: ''Word''. p := code + (Lisp at: ''ip-pc''). s := ctx + (8 * ((Lisp at: ''ip-sp'') + 3))] ifFalse: [p := b]] ifFalse: [a = (Lisp at: ''st-false'') ifTrue: [p := p + 3] ifFalse: [Lisp at: ''ip-pc'' put: p - code. Lisp at: ''ip-sp'' put: ((s - ctx) >> 3) - 3. self mustBeBoolean: (a as: ''Oop'') pc: p - code. (Lisp at: ''run-break'') ifTrue: [^0]. Sys enableInterrupts. Sys disableInterrupts. ctx := (Lisp at: ''ip-ctx'') as: ''Word''. code := (Lisp at: ''ip-code'') as: ''Word''. p := code + (Lisp at: ''ip-pc''). s := ctx + (8 * ((Lisp at: ''ip-sp'') + 3))]]]. [#(26 33)] -> [a := (Memory at: s - 16). b := (Memory at: s - 8). k := Memory u8At: p + 2. r := 0. ((a bitAnd: b) bitAnd: 1) ifTrue: [k caseOf: {[0] -> [r := (self intVal: (a as: ''Oop'')) + (self intVal: (b as: ''Oop'')). r := (self isFitsInt: r) ifTrue: [(self stInt: r) as: ''Word''] ifFalse: [0]]. [1] -> [r := (self intVal: (a as: ''Oop'')) - (self intVal: (b as: ''Oop'')). r := (self isFitsInt: r) ifTrue: [(self stInt: r) as: ''Word''] ifFalse: [0]]. [2] -> [r := a < b ifTrue: [(Lisp at: ''st-true'') as: ''Word''] ifFalse: [(Lisp at: ''st-false'') as: ''Word'']]. [3] -> [r := a > b ifTrue: [(Lisp at: ''st-true'') as: ''Word''] ifFalse: [(Lisp at: ''st-false'') as: ''Word'']]. [4] -> [r := a <= b ifTrue: [(Lisp at: ''st-true'') as: ''Word''] ifFalse: [(Lisp at: ''st-false'') as: ''Word'']]. [5] -> [r := a >= b ifTrue: [(Lisp at: ''st-true'') as: ''Word''] ifFalse: [(Lisp at: ''st-false'') as: ''Word'']]. [6] -> [r := a = b ifTrue: [(Lisp at: ''st-true'') as: ''Word''] ifFalse: [(Lisp at: ''st-false'') as: ''Word'']]. [7] -> [r := a ~= b ifTrue: [(Lisp at: ''st-true'') as: ''Word''] ifFalse: [(Lisp at: ''st-false'') as: ''Word'']]. [8] -> [r := (Lisp call: ''int-mul'' with: (self intVal: (a as: ''Oop'')) with: (self intVal: (b as: ''Oop'')))]}]. k = 9 ifTrue: [a = b ifTrue: [r := (Lisp at: ''st-true'') as: ''Word''] ifFalse: [(Lisp at: ''fwd-live'') not ifTrue: [r := (Lisp at: ''st-false'') as: ''Word'']]]. r ifTrue: [s := s - 8. Memory at: s - 8 put: r. p := p + 3] ifFalse: [Lisp at: ''ip-pc'' put: p - code. Lisp at: ''ip-sp'' put: ((s - ctx) >> 3) - 3. fn2 := Memory at: (Lisp at: ''op-table'') + ((self fetch) * 8). fn2 value. (Lisp at: ''run-break'') ifTrue: [^0]. Sys enableInterrupts. Sys disableInterrupts. ctx := (Lisp at: ''ip-ctx'') as: ''Word''. code := (Lisp at: ''ip-code'') as: ''Word''. p := code + (Lisp at: ''ip-pc''). s := ctx + (8 * ((Lisp at: ''ip-sp'') + 3))]]. [28] -> [r := (self specialInline: s p: p ctx: ctx code: code). r > 0 ifTrue: [s := r. p := p + 3] ifFalse: [r = 0 ifTrue: [b := Memory u8At: p + 1. k := Memory u8At: p + 2. p := p + 3. Lisp at: ''ip-pc'' put: p - code. Lisp at: ''ip-sp'' put: ((s - ctx) >> 3) - 3. Lisp call: ''gc-check!''. self send: (self curLit: b) argc: k super: 0. (Lisp at: ''run-break'') ifTrue: [^0]. Sys enableInterrupts. Sys disableInterrupts. ctx := (Lisp at: ''ip-ctx'') as: ''Word''. code := (Lisp at: ''ip-code'') as: ''Word''. p := code + (Lisp at: ''ip-pc''). s := ctx + (8 * ((Lisp at: ''ip-sp'') + 3))] ifFalse: [Lisp at: ''ip-pc'' put: p - code. Lisp at: ''ip-sp'' put: ((s - ctx) >> 3) - 3. fn3 := Memory at: (Lisp at: ''op-table'') + ((self fetch) * 8). fn3 value. (Lisp at: ''run-break'') ifTrue: [^0]. Sys enableInterrupts. Sys disableInterrupts. ctx := (Lisp at: ''ip-ctx'') as: ''Word''. code := (Lisp at: ''ip-code'') as: ''Word''. p := code + (Lisp at: ''ip-pc''). s := ctx + (8 * ((Lisp at: ''ip-sp'') + 3))]]]} otherwise: [Lisp at: ''ip-pc'' put: p - code. Lisp at: ''ip-sp'' put: ((s - ctx) >> 3) - 3. fn4 := Memory at: (Lisp at: ''op-table'') + ((self fetch) * 8). fn4 value. (Lisp at: ''run-break'') ifTrue: [^0]. Sys enableInterrupts. Sys disableInterrupts. ctx := (Lisp at: ''ip-ctx'') as: ''Word''. code := (Lisp at: ''ip-code'') as: ''Word''. p := code + (Lisp at: ''ip-pc''). s := ctx + (8 * ((Lisp at: ''ip-sp'') + 3))]]
  ]
  SysRtInterp class >> runHooked [
    <lisp: ''run-hooked!''>
    <inline>
    | fn |
    [(Lisp at: ''run-break'') = 0] whileTrue: [Sys enableInterrupts. Sys disableInterrupts. fn := Memory at: (Lisp at: ''op-table'') + ((self fetch) * 8). fn value]
  ]
  SysRtInterp class >> stSend: rcv sel: sel argc: argc a: a b: b c: c [
    <lisp: ''st-send''>
    <arg: #rcv type: ''Oop''>
    <arg: #c type: ''Oop''>
    <arg: #b type: ''Oop''>
    <arg: #a type: ''Oop''>
    <returns: ''Oop''>
    <arg: #sel type: ''Oop''>
    | asm m ctx r |
    asm := Lisp call: ''asm-new'' with: 0 with: 0.
    Lisp call: ''asm-reserve!'' with: asm with: 4.
    Lisp call: ''asm-op!'' with: asm with: self opSend with: (Lisp call: ''asm-lit!'' with: asm with: sel) with: argc.
    Lisp call: ''asm-op!'' with: asm with: self opReturnTop with: 0 with: 0.
    m := Lisp call: ''asm-finish!'' with: asm with: (Lisp at: ''st-nil'') with: (Lisp at: ''cls-object'').
    ctx := self newContext: m rcv: (Lisp at: ''st-nil'') sender: (Lisp at: ''st-nil'') outer: (Lisp at: ''st-nil'').
    Lisp call: ''run-outer-push!''.
    Lisp at: ''ip-ctx'' put: ctx.
    self ctxCache.
    Lisp at: ''ip-pc'' put: 0.
    Lisp at: ''ip-sp'' put: self cFixed.
    self push: rcv.
    argc > 0 ifTrue: [self push: a].
    argc > 1 ifTrue: [self push: b].
    argc > 2 ifTrue: [self push: c].
    r := Lisp call: ''run!''.
    Lisp call: ''run-outer-pop!''.
    ^r
  ]
  SysRtInterp class >> stSend0: rcv sel: sel [
    <lisp: ''st-send0''>
    <inline>
    <arg: #rcv type: ''Oop''>
    <returns: ''Oop''>
    <arg: #sel type: ''Oop''>
    ^self stSend: rcv sel: sel argc: 0 a: (0 as: ''Oop'') b: (0 as: ''Oop'') c: (0 as: ''Oop'')
  ]
  SysRtInterp class >> stSend1: rcv sel: sel a: a [
    <lisp: ''st-send1''>
    <inline>
    <arg: #sel type: ''Oop''>
    <arg: #rcv type: ''Oop''>
    <arg: #a type: ''Oop''>
    <returns: ''Oop''>
    ^self stSend: rcv sel: sel argc: 1 a: a b: (0 as: ''Oop'') c: (0 as: ''Oop'')
  ]
  SysRtInterp class >> stSend2: rcv sel: sel a: a b: b [
    <lisp: ''st-send2''>
    <inline>
    <arg: #rcv type: ''Oop''>
    <arg: #b type: ''Oop''>
    <arg: #a type: ''Oop''>
    <returns: ''Oop''>
    <arg: #sel type: ''Oop''>
    ^self stSend: rcv sel: sel argc: 2 a: a b: b c: (0 as: ''Oop'')
  ]
  SysRtInterp class >> makePrimMethod: nargs prim: prim sel: sel owner: owner [
    <lisp: ''make-prim-method''>
    <inline>
    <returns: ''Oop''>
    <arg: #sel type: ''Oop''>
    <arg: #owner type: ''Oop''>
    | a m |
    a := Lisp call: ''asm-new'' with: nargs with: 0.
    Lisp call: ''asm-op!'' with: a with: self opReturnSelf with: 0 with: 0.
    m := Lisp call: ''asm-finish!'' with: a with: sel with: owner.
    self oopAtPut: m i: self mPrim v: (self stInt: prim).
    ^m
  ]
  SysRtInterp class >> installBlockPrims [
    <lisp: ''install-block-prims!''>
    Lisp call: ''method-install!'' with: (Lisp at: ''cls-block'') with: (Lisp call: ''st-symbol'' with: ''value'') with: (self makePrimMethod: 0 prim: 100 sel: (Lisp call: ''st-symbol'' with: ''value'') owner: (Lisp at: ''cls-block'')).
    Lisp call: ''method-install!'' with: (Lisp at: ''cls-block'') with: (Lisp call: ''st-symbol'' with: ''value:'') with: (self makePrimMethod: 1 prim: 101 sel: (Lisp call: ''st-symbol'' with: ''value:'') owner: (Lisp at: ''cls-block'')).
    Lisp call: ''method-install!'' with: (Lisp at: ''cls-block'') with: (Lisp call: ''st-symbol'' with: ''value:value:'') with: (self makePrimMethod: 2 prim: 102 sel: (Lisp call: ''st-symbol'' with: ''value:value:'') owner: (Lisp at: ''cls-block'')).
    Lisp call: ''method-install!'' with: (Lisp at: ''cls-block'') with: (Lisp call: ''st-symbol'' with: ''value:value:value:'') with: (self makePrimMethod: 3 prim: 103 sel: (Lisp call: ''st-symbol'' with: ''value:value:value:'') owner: (Lisp at: ''cls-block'')).
    ^Lisp call: ''method-install!'' with: (Lisp at: ''cls-block'') with: (Lisp call: ''st-symbol'' with: ''value:value:value:value:'') with: (self makePrimMethod: 4 prim: 104 sel: (Lisp call: ''st-symbol'' with: ''value:value:value:value:'') owner: (Lisp at: ''cls-block''))
  ]
  SysRtInterp class >> optRedirect: m [
    <lisp: ''opt-redirect''>
    <returns: ''Oop''>
    | e |
    ((Lisp at: ''opt-live'') and: [(m > 0) and: [SysRtBase hashHas: (Lisp at: ''opt-index'') k: (Lisp call: ''oop-oid'' with: m)]]) ifTrue: [e := self oopAt: (Lisp at: ''opt-entries'') i: (SysRtBase hashGet: (Lisp at: ''opt-index'') k: (Lisp call: ''oop-oid'' with: m)) - 1. (e ~= (Lisp at: ''st-nil'') and: [(self oopAt: e i: 0) = m]) ifTrue: [^self oopAt: e i: 1]. ^(m) as: ''Oop''].
    ^(m) as: ''Oop''
  ]
  SysRtInterp class >> optEntryOf: m [
    <lisp: ''opt-entry-of''>
    <returns: ''Oop''>
    <arg: #m type: ''Oop''>
    | e |
    ((Lisp at: ''opt-index'') and: [SysRtBase hashHas: (Lisp at: ''opt-index'') k: (Lisp call: ''oop-oid'' with: m)]) ifTrue: [e := self oopAt: (Lisp at: ''opt-entries'') i: (SysRtBase hashGet: (Lisp at: ''opt-index'') k: (Lisp call: ''oop-oid'' with: m)) - 1. (e ~= (Lisp at: ''st-nil'') and: [(self oopAt: e i: 0) = m]) ifTrue: [^e]. ^(0) as: ''Oop''].
    ^(0) as: ''Oop''
  ]
  SysRtInterp class >> optValidity: opt m: m [
    <lisp: ''opt-validity''>
    <var: #r type: ''Oop''>
    <arg: #opt type: ''Oop''>
    <arg: #m type: ''Oop''>
    <returns: ''Oop''>
    | lits r i l |
    lits := self methLits: opt.
    r := (0) as: ''Oop''.
    i := 0.
    lits ~= (Lisp at: ''st-nil'') ifTrue: [[r = 0 and: [i < (self oopSize: lits)]] whileTrue: [l := self oopAt: lits i: i. ((Lisp call: ''vf-assoc?'' with: l) and: [(self oopAt: l i: 0) = m]) ifTrue: [r := l]. i := i + 1]].
    ^r
  ]
  SysRtInterp class >> optUnlinkAt: i [
    <lisp: ''opt-unlink-at!''>
    | e v j |
    e := self oopAt: (Lisp at: ''opt-entries'') i: i.
    e ~= (Lisp at: ''st-nil'') ifTrue: [v := self optValidity: (self oopAt: e i: 1) m: (self oopAt: e i: 0). v ifTrue: [self oopAtPut: v i: 1 v: (Lisp at: ''st-false'')]. self ctxAtPut: (self oopAt: e i: 1) i: self mJit v: (self optDeadJit as: ''Oop''). j := self oopAt: (self oopAt: e i: 0) i: self mJit. ((self isInt: j) and: [(self intVal: j) < -1]) ifTrue: [self optCountReset: j]. SysRtBase hashRemove: (Lisp at: ''opt-index'') k: (Lisp call: ''oop-oid'' with: (self oopAt: e i: 0)). self oopAtPut: (Lisp at: ''opt-entries'') i: i v: (Lisp at: ''st-nil''). Lisp at: ''opt-live'' put: (Lisp at: ''opt-live'') - 1. Lisp at: ''opt-links-undone'' put: (Lisp at: ''opt-links-undone'') + 1. ^Lisp call: ''mc-flush!''].
    ^0
  ]
  SysRtInterp class >> optLink: m opt: opt deps: deps e: e [
    <lisp: ''opt-link!''>
    <arg: #opt type: ''Oop''>
    <arg: #m type: ''Oop''>
    <arg: #e type: ''Oop''>
    <arg: #deps type: ''Oop''>
    | old i a j |
    old := self optEntryOf: m.
    i := 0.
    (Lisp at: ''opt-index'') = 0 ifTrue: [Lisp at: ''opt-index'' put: (SysRtBase hashNew: 0)].
    old ifTrue: [self optUnlinkAt: (SysRtBase hashGet: (Lisp at: ''opt-index'') k: (Lisp call: ''oop-oid'' with: m)) - 1].
    [i < (Lisp at: ''opt-nentries'') and: [(self oopAt: (Lisp at: ''opt-entries'') i: i) ~= (Lisp at: ''st-nil'')]] whileTrue: [i := i + 1].
    ((Lisp at: ''opt-entries'') = 0 or: [i >= (self oopSize: (Lisp at: ''opt-entries''))]) ifTrue: [a := Lisp call: ''array-new'' with: ((Lisp at: ''opt-entries'') ifTrue: [2 * (self oopSize: (Lisp at: ''opt-entries''))] ifFalse: [64]). (Lisp at: ''opt-entries'') ifTrue: [Lisp call: ''copy-elements!'' with: a with: 0 with: (Lisp at: ''opt-entries'') with: 0 with: (Lisp at: ''opt-nentries'')]. Lisp at: ''opt-entries'' put: a].
    self ctxAtPut: e i: 0 v: m.
    self ctxAtPut: e i: 1 v: opt.
    self ctxAtPut: e i: 2 v: deps.
    j := self oopAt: opt i: self mJit.
    ((self isPtr: j) or: [(self isInt: j) and: [(self intVal: j) > 1]]) ifTrue: [self ctxAtPut: opt i: self mJit v: (self stInt: 1)].
    self oopAtPut: (Lisp at: ''opt-entries'') i: i v: e.
    i >= (Lisp at: ''opt-nentries'') ifTrue: [Lisp at: ''opt-nentries'' put: i + 1].
    SysRtBase hashPut: (Lisp at: ''opt-index'') k: (Lisp call: ''oop-oid'' with: m) v: i + 1.
    Lisp at: ''opt-live'' put: (Lisp at: ''opt-live'') + 1.
    Lisp at: ''opt-links-made'' put: (Lisp at: ''opt-links-made'') + 1.
    ^Lisp call: ''mc-flush!''
  ]
  SysRtInterp class >> optInvalidateSelector: sel [
    <lisp: ''opt-invalidate-selector!''>
    | i e deps j hit w |
    "*facts* dans les dépendances : défaite à toute installation ou tout retrait d''une méthode
     (version qui se fie aux faits de type, monde clos : épique #413, étape 6)"
    (Lisp at: ''opt-live'') ifTrue: [w := Lisp call: ''st-symbol'' with: ''*facts*''. i := 0. [i < (Lisp at: ''opt-nentries'')] whileTrue: [e := self oopAt: (Lisp at: ''opt-entries'') i: i. e ~= (Lisp at: ''st-nil'') ifTrue: [deps := self oopAt: e i: 2. j := 0. hit := (self methSel: (self oopAt: e i: 0)) = sel. [hit not and: [j < (self oopSize: deps)]] whileTrue: [((self oopAt: deps i: j) = sel or: [(self oopAt: deps i: j) = w]) ifTrue: [hit := 1]. j := j + 1]. hit ifTrue: [self optUnlinkAt: i]]. i := i + 1]. ^0].
    ^0
  ]
  SysRtInterp class >> optUnlinkAll [
    <lisp: ''opt-unlink-all!''>
    | i |
    (Lisp at: ''opt-live'') ifTrue: [i := 0. [i < (Lisp at: ''opt-nentries'')] whileTrue: [self optUnlinkAt: i. i := i + 1]. ^0].
    ^0
  ]
  SysRtInterp class >> optReplaced: old [
    <lisp: ''opt-replaced!''>
    <arg: #old type: ''Oop''>
    ((Lisp at: ''opt-live'') and: [(self isPtr: old) and: [(Lisp call: ''class-obj?'' with: old) or: [(self oopClass: old) = (Lisp at: ''cls-method'')]]]) ifTrue: [^self optUnlinkAll].
    ^0
  ]
  SysRtInterp class >> optBeforeImage [
    <lisp: ''opt-before-image!''>
    <inline>
    self optUnlinkAll.
    (Lisp at: ''opt-hits'') ifTrue: [Memory fill: (Lisp at: ''opt-hits'') words: 2 * 65536 with: 0].
    Lisp at: ''opt-queue'' put: 0.
    Lisp at: ''opt-qn'' put: 0
  ]
  SysRtInterp class >> optAfterImport [
    <lisp: ''opt-after-import!''>
    Lisp at: ''opt-entries'' put: 0.
    Lisp at: ''opt-nentries'' put: 0.
    Lisp at: ''opt-index'' put: 0.
    ^Lisp call: ''stjit-profiles-forget!''
  ]
  SysRtInterp class >> optDeadEnter: m [
    <lisp: ''opt-dead-enter!''>
    <inline>
    <arg: #m type: ''Oop''>
    Lisp at: ''ip-code'' put: (Lisp at: ''opt-dead-trap'')
  ]
  SysRtInterp class >> isOptMapHas: m pc: pc [
    <lisp: ''opt-map-has?''>
    <arg: #m type: ''Oop''>
    | lits r mp pcs i |
    lits := self methLits: m.
    r := 0.
    (lits ~= (Lisp at: ''st-nil'') and: [(self oopSize: lits) > 0]) ifTrue: [mp := self oopAt: lits i: (self oopSize: lits) - 1. ((self isPtr: mp) and: [((self oopClass: mp) = (Lisp call: ''find-class'' with: ''DeoptMap'')) and: [Lisp call: ''ptr-array?'' with: (self oopAt: mp i: 1)]]) ifTrue: [pcs := self oopAt: mp i: 1. i := 0. [r not and: [i < (self oopSize: pcs)]] whileTrue: [(self oopAt: pcs i: i) = (self stInt: pc) ifTrue: [r := 1]. i := i + 1]]].
    ^r
  ]
  SysRtInterp class >> opHOptDead [
    <lisp: ''op-h-opt-dead''>
    | m |
    Lisp at: ''ip-pc'' put: (Lisp at: ''ip-pc'') - 1.
    m := self oopAt: (Lisp at: ''ip-ctx'') i: self cMethod.
    Lisp at: ''ip-code'' put: (self oopAt: m i: self mCode) + 24.
    (self isOptMapHas: m pc: (Lisp at: ''ip-pc'')) ifTrue: [self ctxEscapeChain: (Lisp at: ''ip-ctx''). self push: (Lisp at: ''ip-ctx''). ^self send: (Lisp call: ''st-symbol'' with: ''deoptimize'') argc: 0 super: 0].
    ^0
  ]
  SysRtInterp class >> optProfFrames: m pc: pc [
    <lisp: ''opt-prof-frames!''>
    <arg: #m type: ''Oop''>
    | lits mp r org scopes i k s o n d |
    lits := self methLits: m.
    mp := 0.
    r := 0.
    ((Lisp at: ''opt-map-class'') and: [(lits ~= (Lisp at: ''st-nil'')) and: [(self oopSize: lits) > 0]]) ifTrue: [mp := self oopAt: lits i: (self oopSize: lits) - 1. ((self isPtr: mp) and: [((self oopClass: mp) = (Lisp at: ''opt-map-class'')) and: [(Lisp call: ''ptr-array?'' with: (self oopAt: mp i: 2)) and: [Lisp call: ''ptr-array?'' with: (self oopAt: mp i: 3)]]]) ifTrue: [org := self oopAt: mp i: 2. scopes := self oopAt: mp i: 3. i := 0. k := -1. s := 0. o := 0. n := 0. [(i + 2) < (self oopSize: org)] whileTrue: [(self intVal: (self oopAt: org i: i)) <= pc ifTrue: [k := i]. i := i + 3]. k >= 0 ifTrue: [s := self intVal: (self oopAt: org i: k + 1). o := self intVal: (self oopAt: org i: k + 2). [s >= 0 and: [(s < (self oopSize: scopes)) and: [n < 64]]] whileTrue: [d := self oopAt: scopes i: s. SysRtBase vecPush: (Lisp at: ''prof-frames'') x: (Lisp call: ''prof-key'' with: (self oopAt: d i: 0)). SysRtBase vecPush: (Lisp at: ''prof-frames'') x: (Lisp call: ''prof-line'' with: (self oopAt: d i: 0) with: o). o := self intVal: (self oopAt: d i: 2). s := self intVal: (self oopAt: d i: 1). n := n + 1]. r := 1]]].
    ^r
  ]
  "seuil t de l''optimiseur (0 le coupe) : une traduction entre dans la file à sa 4 t-ième activation
   (opt-countdown : la moyenne de l''ancien échantillonnage, une méthode toutes les t activations et 4
   échantillons), à sa première au seuil 1 ; table des compteurs (opt-hits) faite ici"
  SysRtInterp class >> optConfigure: t [
    <lisp: ''opt-configure!''>
    <inline>
    t > 0 ifTrue: [Lisp at: ''stjit-profiling'' put: 1].
    Lisp at: ''opt-threshold'' put: (self max: t b: 0).
    Lisp at: ''opt-countdown'' put: (t = 1 ifTrue: [1] ifFalse: [4 * t]).
    (t > 0 and: [(Lisp at: ''opt-hits'') = 0]) ifTrue: [Lisp at: ''opt-hits'' put: (SysRtBase xmalloc: 16 * 65536)]
  ]
  "le compteur de la traduction désignée par j (état du JIT) repart de zéro (version déliée : l''originale peut de nouveau entrer dans la file)"
  SysRtInterp class >> optCountReset: j [
    <lisp: ''opt-count-reset!''>
    <arg: #j type: ''Oop''>
    (Lisp at: ''opt-hits'') = 0 ifTrue: [^0].
    Memory at: (Lisp at: ''opt-hits'') + (((j as: ''Word'') << 2) bitAnd: 524280) put: 0.
    ^0
  ]
  "compte une activation de la traduction e de m (épique #413, étape 1) : un compteur par traduction,
   dans une table à accès direct par l''adresse de son code (2^16 mots ; deux traductions de même
   case additionnent leurs comptes, toujours de la même façon), au lieu d''échantillons pris toutes les t activations
   de n''importe quelle méthode : le choix d''une méthode ne dépend plus de ce que font les autres. Elle
   entre dans la file quand son compte atteint opt-countdown, une seule fois (le compte le dépasse
   ensuite ; remis à zéro quand sa version est déliée)"
  SysRtInterp class >> optSample: m j: j [
    <lisp: ''opt-sample!''>
    <arg: #j type: ''Oop''>
    <returns: ''Oop''>
    <arg: #m type: ''Oop''>
    | c n |
    "case de j (état du JIT de m, un SmallInteger qui désigne la traduction) : 8 fois ses 16 bits bas"
    c := (Lisp at: ''opt-hits'') + (((j as: ''Word'') << 2) bitAnd: 524280).
    n := (Memory at: c) + 1.
    Memory at: c put: n.
    n = (Lisp at: ''opt-countdown'') ifTrue: [^(self optEnqueue: m) as: ''Oop''].
    ^(0) as: ''Oop''
  ]
  SysRtInterp class >> optEnqueue: m [
    <lisp: ''opt-enqueue!''>
    <arg: #m type: ''Oop''>
    (Lisp at: ''opt-queue'') = 0 ifTrue: [Lisp at: ''opt-queue'' put: (Lisp call: ''array-new'' with: (Lisp at: ''opt-queue-max''))].
    (Lisp at: ''opt-qn'') < (Lisp at: ''opt-queue-max'') ifTrue: [self oopAtPut: (Lisp at: ''opt-queue'') i: (Lisp at: ''opt-qn'') v: m. Lisp at: ''opt-qn'' put: (Lisp at: ''opt-qn'') + 1. Lisp at: ''opt-queued'' put: (Lisp at: ''opt-queued'') + 1. (Lisp at: ''opt-sem'') ifTrue: [^Lisp call: ''sem-signal!'' with: (Lisp at: ''opt-sem'')]. ^0].
    ^0
  ]
  SysRtInterp class >> optControlPrim: argc [
    <lisp: ''opt-control-prim!''>
    | rcv x m i |
    rcv := self arg: argc i: 0.
    x := self arg: argc i: 1.
    (argc = 1 and: [(rcv = (Lisp at: ''st-smirror'')) and: [((Lisp at: ''st-smirror'') ~= 0) and: [(self isPtr: x) and: [((self oopClass: x) = (Lisp at: ''cls-symbol'')) and: [Lisp call: ''st-str='' with: x with: ''profile'']]]]]) ifTrue: [Lisp at: ''stjit-profiling'' put: 1. ^self primReturn: argc v: (Lisp at: ''st-nil'')].
    (argc = 1 and: [(rcv = (Lisp at: ''st-smirror'')) and: [((Lisp at: ''st-smirror'') ~= 0) and: [(self isPtr: x) and: [((self oopClass: x) = (Lisp at: ''cls-symbol'')) and: [Lisp call: ''st-str='' with: x with: ''report'']]]]]) ifTrue: [^self optReport: argc].
    (argc = 1 and: [(rcv = (Lisp at: ''st-smirror'')) and: [((Lisp at: ''st-smirror'') ~= 0) and: [x = (Lisp at: ''st-nil'') or: [((self isInt: x) and: [(self intVal: x) >= 0]) or: [(self isPtr: x) and: [(self oopClass: x) = (Lisp call: ''find-class'' with: ''Semaphore'')]]]]]]) ifTrue: [(self isInt: x) ifTrue: [self optConfigure: (self intVal: x)] ifFalse: [x ~= (Lisp at: ''st-nil'') ifTrue: [Lisp at: ''opt-sem'' put: x]]. (Lisp at: ''opt-qn'') > 0 ifTrue: [m := self oopAt: (Lisp at: ''opt-queue'') i: 0. i := 1. [i < (Lisp at: ''opt-qn'')] whileTrue: [self oopAtPut: (Lisp at: ''opt-queue'') i: i - 1 v: (self oopAt: (Lisp at: ''opt-queue'') i: i). i := i + 1]. Lisp at: ''opt-qn'' put: (Lisp at: ''opt-qn'') - 1. self oopAtPut: (Lisp at: ''opt-queue'') i: (Lisp at: ''opt-qn'') v: (Lisp at: ''st-nil''). ^self primReturn: argc v: m]. ^self primReturn: argc v: (Lisp at: ''st-nil'')].
    "une CompiledMethod : traduite par le JIT des méthodes seulement après au moins 1 000 activations
     (seuil propre, si elle n''est pas déjà traduite ; rien sans JIT) : le code de l''optimiseur, gros et
     surtout froid, coûte plus à traduire qu''à interpréter, sauf ses méthodes chaudes (épique #413,
     étape 7)"
    (argc = 1 and: [(rcv = (Lisp at: ''st-smirror'')) and: [((Lisp at: ''st-smirror'') ~= 0) and: [(self isPtr: x) and: [(self oopClass: x) = (Lisp at: ''cls-method'')]]]]) ifTrue: [
      m := self oopAt: x i: self mJit.
      (((self isInt: m) and: [(self intVal: m) < -1]) not and: [(Lisp at: ''stjit-threshold'') > 0])
        ifTrue: [self oopAtPut: x i: self mJit v: (self stInt: (self max: (Lisp at: ''stjit-threshold'') b: 1000))].
      ^self primReturn: argc v: (Lisp at: ''st-nil'')].
    "un Array d''une CompiledMethod traduite sans profil d''envois (traduction gardée dans l''image, faite
     avant le profil) : retraduite à sa prochaine activation (pas au seuil : elle est chaude), avec un profil, pour que l''optimiseur puisse la
     lire (épique #413, étape 2) ; l''ancien code reste pour les activations en cours"
    (argc = 1 and: [(rcv = (Lisp at: ''st-smirror'')) and: [((Lisp at: ''st-smirror'') ~= 0) and: [(self isPtr: x) and: [((self oopClass: x) = (Lisp at: ''cls-array'')) and: [(self oopSize: x) = 1]]]]]) ifTrue: [
      i := self oopAt: x i: 0.
      ((self isPtr: i) and: [(self oopClass: i) = (Lisp at: ''cls-method'')]) ifTrue: [
        m := self oopAt: i i: self mJit.
        (((self isInt: m) and: [(self intVal: m) < -1]) and: [((Lisp at: ''stjit-profiling'') ~= 0) and: [(Lisp call: ''stjit-profile-at'' with: -2 - (self intVal: m)) = 0]])
          ifTrue: [self oopAtPut: i i: self mJit v: (self stInt: 1)]].
      ^self primReturn: argc v: (Lisp at: ''st-nil'')].
    ^0
  ]
  SysRtInterp class >> optReport: argc [
    <lisp: ''opt-report!''>
    | r a i k e |
    Lisp call: ''gc-ensure!'' with: 8 * (32 + (Lisp at: ''opt-live'')).
    r := Lisp call: ''array-new'' with: 7.
    a := Lisp call: ''array-new'' with: (Lisp at: ''opt-live'').
    i := 0.
    k := 0.
    [i < (Lisp at: ''opt-nentries'') and: [k < (Lisp at: ''opt-live'')]] whileTrue: [e := self oopAt: (Lisp at: ''opt-entries'') i: i. e ~= (Lisp at: ''st-nil'') ifTrue: [self ctxAtPut: a i: k v: (self oopAt: e i: 0). k := k + 1]. i := i + 1].
    self ctxAtPut: r i: 0 v: (self stInt: (Lisp at: ''opt-links-made'')).
    self ctxAtPut: r i: 1 v: (self stInt: (Lisp at: ''opt-links-undone'')).
    self ctxAtPut: r i: 2 v: (self stInt: (Lisp at: ''opt-live'')).
    self ctxAtPut: r i: 3 v: (self stInt: (Lisp at: ''opt-deopts'')).
    self ctxAtPut: r i: 4 v: (self stInt: (Lisp at: ''opt-queued'')).
    self ctxAtPut: r i: 5 v: (self stInt: (Lisp at: ''opt-threshold'')).
    self ctxAtPut: r i: 6 v: a.
    ^self primReturn: argc v: r
  ]
  SysRtInterp class >> optStart: t [
    <lisp: ''opt-start!''>
    <returns: ''Oop''>
    | g |
    self optConfigure: t.
    t > 0 ifTrue: [g := Lisp call: ''global-find'' with: ''Optimizer''. (g ~= 0 and: [(self oopAt: g i: 1) ~= (Lisp at: ''st-nil'')]) ifTrue: [^self stSend1: (self oopAt: g i: 1) sel: (Lisp call: ''st-symbol'' with: ''startFromRuntime:'') a: (self stInt: t)]. ^(0) as: ''Oop''].
    ^(0) as: ''Oop''
  ]
  SysRtInterp class >> optVerify: opt cls: cls [
    <lisp: ''opt-verify!''>
    <inline>
    <arg: #opt type: ''Oop''>
    <arg: #cls type: ''Oop''>
    | r |
    Lisp at: ''vf-allow-optimized'' put: 1.
    r := Lisp call: ''method-verify-top!'' with: opt with: cls.
    Lisp at: ''vf-allow-optimized'' put: 0.
    ^r
  ]
  SysRtInterp class >> optPrim: n argc: argc [
    <lisp: ''opt-prim!''>
    <var: #e2 type: ''Oop''>
    | rcv opt m deps src e copy i lits e2 |
    rcv := self arg: argc i: 0.
    n = 356 ifTrue: [opt := self arg: argc i: 1. m := self arg: argc i: 2. deps := self arg: argc i: 3. (rcv = (Lisp at: ''st-smirror'') and: [((Lisp at: ''st-smirror'') ~= 0) and: [(argc = 3) and: [(self isPtr: m) and: [(self oopClass: m) = (Lisp at: ''cls-method'')]]]]) not ifTrue: [^0]. opt = (Lisp at: ''st-nil'') ifTrue: [(self optEntryOf: m) ifTrue: [self optUnlinkAt: (SysRtBase hashGet: (Lisp at: ''opt-index'') k: (Lisp call: ''oop-oid'' with: m)) - 1]. ^self primReturn: argc v: m]. ((self methPrim: m) = 0 and: [(self isPtr: opt) and: [((self oopClass: opt) = (Lisp at: ''cls-method'')) and: [(opt ~= m) and: [((self methPrim: opt) = 0) and: [((self methSel: opt) = (self methSel: m)) and: [((self methOwner: opt) = (self methOwner: m)) and: [((self methNargs: opt) = (self methNargs: m)) and: [(Lisp call: ''ptr-array?'' with: deps) and: [(((self methNtemps: opt) + (self methStack: opt)) >= ((self methNtemps: m) + (self methStack: m))) and: [(self isOptSymbols: deps) and: [self optVerify: opt cls: (self methOwner: m)]]]]]]]]]]]) not ifTrue: [^0]. Lisp call: ''gc-ensure!'' with: 512 + (8 * (self oopSize: (self arg: argc i: 3))). src := self arg: argc i: 3. e := Lisp call: ''array-new'' with: 3. copy := 0. i := 0. copy := Lisp call: ''array-new'' with: (self oopSize: src). [i < (self oopSize: src)] whileTrue: [self ctxAtPut: copy i: i v: (self oopAt: src i: i). i := i + 1]. self optLink: (self arg: argc i: 2) opt: (self arg: argc i: 1) deps: copy e: e. lits := self methLits: (self arg: argc i: 1). ((Lisp at: ''opt-map-class'') = 0 and: [(lits ~= (Lisp at: ''st-nil'')) and: [((self oopSize: lits) > 0) and: [self isPtr: (self oopAt: lits i: (self oopSize: lits) - 1)]]]) ifTrue: [Lisp at: ''opt-map-class'' put: (self oopClass: (self oopAt: lits i: (self oopSize: lits) - 1))]. Lisp call: ''opt-vm-text!'' with: (self arg: argc i: 1). ^self primReturn: argc v: (self arg: argc i: 2)].
    n = 357 ifTrue: [e2 := ((self isPtr: rcv) and: [(self oopClass: rcv) = (Lisp at: ''cls-method'')]) ifTrue: [self optEntryOf: rcv] ifFalse: [0 as: ''Oop'']. ^self primReturn: argc v: (e2 ifTrue: [self oopAt: e2 i: 1] ifFalse: [(Lisp at: ''st-nil'')])].
    n = 358 ifTrue: [^self optDeoptPrim: argc].
    n = 359 ifTrue: [^self optControlPrim: argc].
    ^(Lisp at: ''prim-unknown'')
  ]
  SysRtInterp class >> optDepthAt: m cls: cls pc: pc insend: insend [
    <lisp: ''opt-depth-at''>
    <arg: #m type: ''Oop''>
    <arg: #cls type: ''Oop''>
    | len |
    len := self oopSize: (self methCode: m).
    ((Lisp call: ''method-verify-top!'' with: m with: cls) and: [Lisp at: ''vf-chain-n'' put: 0. (Lisp call: ''vf-code-ok?'' with: m with: cls with: 0) and: [(pc >= 0) and: [(pc < len) and: [(Memory u8At: (Lisp at: ''vf-start'') + pc) and: [(Memory at: (Lisp at: ''vf-depth'') + (pc * 8)) >= 0]]]]]) ifTrue: [insend ifTrue: [(pc >= 3 and: [(Memory u8At: (Lisp at: ''vf-start'') + (pc - 3)) and: [self isOptSendOp: (self oopByteAt: (self methCode: m) i: pc - 3)]]) ifTrue: [^(Memory at: (Lisp at: ''vf-depth'') + (pc * 8)) - 1]. ^-1]. ^Memory at: (Lisp at: ''vf-depth'') + (pc * 8)].
    ^-1
  ]
  SysRtInterp class >> isOptSendOp: op [
    <lisp: ''opt-send-op?''>
    <inline>
    ^op = self opSend or: [(op = self opSuperSend) or: [(op = self opSendArith) or: [(op = self opSendSpecial) or: [op = self opIntArith]]]]
  ]
  SysRtInterp class >> isOptBlockFrame: f [
    <lisp: ''opt-block-frame?''>
    <inline>
    <arg: #f type: ''Oop''>
    ^(self oopSize: f) = 6
  ]
  SysRtInterp class >> optOuterIndex: f [
    <lisp: ''opt-outer-index''>
    <inline>
    <arg: #f type: ''Oop''>
    ^self intVal: (self oopAt: f i: 5)
  ]
  SysRtInterp class >> isOptHasLiteral: m x: x [
    <lisp: ''opt-has-literal?''>
    <arg: #x type: ''Oop''>
    <arg: #m type: ''Oop''>
    | lits i r |
    lits := self methLits: m.
    i := 0.
    r := 0.
    lits ~= (Lisp at: ''st-nil'') ifTrue: [[r not and: [i < (self oopSize: lits)]] whileTrue: [(self oopAt: lits i: i) = x ifTrue: [r := 1]. i := i + 1]].
    ^r
  ]
  SysRtInterp class >> optChainPush: frames j: j [
    <lisp: ''opt-chain-push!''>
    <arg: #frames type: ''Oop''>
    | f |
    f := self oopAt: frames i: j.
    (self isOptBlockFrame: f) ifTrue: [self optChainPush: frames j: (self optOuterIndex: f)].
    ^Lisp call: ''vf-chain-push!'' with: (self methNargs: (self oopAt: f i: 0)) + (self methNtemps: (self oopAt: f i: 0))
  ]
  SysRtInterp class >> optHomeMethod: frames j: j [
    <lisp: ''opt-home-method''>
    <returns: ''Oop''>
    <arg: #frames type: ''Oop''>
    | f |
    f := self oopAt: frames i: j.
    (self isOptBlockFrame: f) ifTrue: [^self optHomeMethod: frames j: (self optOuterIndex: f)].
    ^self oopAt: f i: 0
  ]
  SysRtInterp class >> optBlockDepthAt: frames i: i pc: pc insend: insend [
    <lisp: ''opt-block-depth-at''>
    <arg: #frames type: ''Oop''>
    | f m cls len |
    f := self oopAt: frames i: i.
    m := self oopAt: (self oopAt: frames i: i) i: 0.
    cls := self methOwner: (self oopAt: (self oopAt: frames i: i) i: 0).
    len := 0.
    len := self oopSize: (self methCode: m).
    ((Lisp call: ''method-verify-top!'' with: (self optHomeMethod: frames j: i) with: cls) and: [Lisp at: ''vf-chain-n'' put: 0. self optChainPush: frames j: (self optOuterIndex: f). (Lisp call: ''vf-code-ok?'' with: m with: cls with: 1) and: [(pc >= 0) and: [(pc < len) and: [(Memory u8At: (Lisp at: ''vf-start'') + pc) and: [(Memory at: (Lisp at: ''vf-depth'') + (pc * 8)) >= 0]]]]]) ifTrue: [insend ifTrue: [(pc >= 3 and: [(Memory u8At: (Lisp at: ''vf-start'') + (pc - 3)) and: [self isOptSendOp: (self oopByteAt: (self methCode: m) i: pc - 3)]]) ifTrue: [^(Memory at: (Lisp at: ''vf-depth'') + (pc * 8)) - 1]. ^-1]. ^Memory at: (Lisp at: ''vf-depth'') + (pc * 8)].
    ^-1
  ]
  SysRtInterp class >> isOptDclosureOk: v frames: frames i: i dc: dc [
    <lisp: ''opt-dclosure-ok?''>
    <arg: #v type: ''Oop''>
    <arg: #frames type: ''Oop''>
    <arg: #dc type: ''Oop''>
    | m j |
    ^((self isPtr: v) and: [(self oopClass: v) = dc]) not or: [m := self oopAt: v i: 0. j := self oopAt: v i: 1. (self isInt: j) and: [((self intVal: j) >= 0) and: [((self intVal: j) <= i) and: [(self isPtr: m) and: [((self oopClass: m) = (Lisp at: ''cls-method'')) and: [(self isFrozen: m) and: [((self methSel: m) = (Lisp at: ''st-nil'')) and: [self isOptHasLiteral: (self oopAt: (self oopAt: frames i: (self intVal: j)) i: 0) x: m]]]]]]]]
  ]
  SysRtInterp class >> isOptDclosuresOk: a frames: frames i: i dc: dc [
    <lisp: ''opt-dclosures-ok?''>
    <inline>
    <arg: #a type: ''Oop''>
    <arg: #frames type: ''Oop''>
    <arg: #dc type: ''Oop''>
    | k ok |
    k := 0.
    ok := 1.
    [ok and: [k < (self oopSize: a)]] whileTrue: [ok := self isOptDclosureOk: (self oopAt: a i: k) frames: frames i: i dc: dc. k := k + 1].
    ^ok
  ]
  SysRtInterp class >> optDclosureCount: a dc: dc [
    <lisp: ''opt-dclosure-count''>
    <arg: #dc type: ''Oop''>
    <arg: #a type: ''Oop''>
    | k n v |
    k := 0.
    n := 0.
    [k < (self oopSize: a)] whileTrue: [v := self oopAt: a i: k. ((self isPtr: v) and: [(self oopClass: v) = dc]) ifTrue: [n := n + 1]. k := k + 1].
    ^n
  ]
  SysRtInterp class >> isOptFrameOk: frames i: i ctx: ctx insend: insend dc: dc [
    <lisp: ''opt-frame-ok?''>
    <arg: #frames type: ''Oop''>
    <arg: #dc type: ''Oop''>
    <arg: #ctx type: ''Oop''>
    | f m pc r slots stk j om |
    f := self oopAt: frames i: i.
    ^(Lisp call: ''ptr-array?'' with: f) and: [((self oopSize: f) = 5 or: [(self oopSize: f) = 6 and: [i > 0]]) and: [m := self oopAt: f i: 0. pc := self oopAt: f i: 1. r := self oopAt: f i: 2. slots := self oopAt: f i: 3. stk := self oopAt: f i: 4. (self isPtr: m) and: [((self oopClass: m) = (Lisp at: ''cls-method'')) and: [(self isFrozen: m) and: [(Lisp call: ''class-obj?'' with: (self methOwner: m)) and: [(self isInt: pc) and: [(Lisp call: ''ptr-array?'' with: slots) and: [(Lisp call: ''ptr-array?'' with: stk) and: [((self oopSize: slots) = ((self methNargs: m) + (self methNtemps: m))) and: [(Lisp call: ''kind-of?'' with: r with: (self methOwner: m)) and: [(self isOptDclosuresOk: slots frames: frames i: i dc: dc) and: [(self isOptDclosuresOk: stk frames: frames i: i dc: dc) and: [(self isOptBlockFrame: f) ifTrue: [j := self oopAt: f i: 5. (self isInt: j) and: [((self intVal: j) >= 0) and: [((self intVal: j) < i) and: [((self methSel: m) = (Lisp at: ''st-nil'')) and: [(r = (self oopAt: (self oopAt: frames i: (self intVal: j)) i: 2)) and: [(self isOptHasLiteral: (self oopAt: (self oopAt: frames i: (self intVal: j)) i: 0) x: m) and: [(self optBlockDepthAt: frames i: i pc: (self intVal: pc) insend: insend) = (self oopSize: stk)]]]]]]] ifFalse: [(Lisp call: ''vf-sym?'' with: (self methSel: m)) and: [(i = 0 ifTrue: [om := self oopAt: ctx i: self cMethod. r = (self oopAt: ctx i: self cRcv) and: [((self methSel: m) = (self methSel: om)) and: [((self methOwner: m) = (self methOwner: om)) and: [((self methNargs: m) = (self methNargs: om)) and: [(((self cFixed + (self methNargs: m)) + (self methNtemps: m)) + (self methStack: m)) <= (self oopSize: ctx)]]]]] ifFalse: [1]) and: [(self optDepthAt: m cls: (self methOwner: m) pc: (self intVal: pc) insend: insend) = (self oopSize: stk)]]]]]]]]]]]]]]]]
  ]
  SysRtInterp class >> optClosuresFill: c k0: k0 k1: k1 dc: dc [
    <lisp: ''opt-closures-fill!''>
    <var: #o type: ''Oop''>
    <arg: #dc type: ''Oop''>
    <arg: #c type: ''Oop''>
    | k v o b |
    k := k0.
    [k < k1] whileTrue: [v := self oopAt: c i: k. ((self isPtr: v) and: [(self oopClass: v) = dc]) ifTrue: [o := (Memory at: (Lisp at: ''opt-deopt-ctxs'') + ((self intVal: (self oopAt: v i: 1)) * 8)) as: ''Oop''. b := Lisp call: ''oop-alloc'' with: (Lisp at: ''cls-block'') with: self fmtPtr with: 4. self ctxAtPut: b i: 0 v: o. self ctxAtPut: b i: 1 v: (self oopAt: v i: 0). self ctxAtPut: b i: 2 v: (self oopAt: o i: self cRcv). self ctxAtPut: b i: 3 v: (Lisp at: ''st-nil''). self ctxAtPut: c i: k v: b]. k := k + 1]
  ]
  SysRtInterp class >> optFrameFill: c f: f [
    <lisp: ''opt-frame-fill!''>
    <arg: #f type: ''Oop''>
    <arg: #c type: ''Oop''>
    | m slots stk i k |
    m := self oopAt: f i: 0.
    slots := self oopAt: f i: 3.
    stk := self oopAt: f i: 4.
    i := 0.
    k := self cFixed.
    self ctxAtPut: c i: self cMethod v: m.
    self ctxAtPut: c i: self cPc v: (self oopAt: f i: 1).
    [i < (self oopSize: slots)] whileTrue: [self ctxAtPut: c i: k v: (self oopAt: slots i: i). i := i + 1. k := k + 1].
    i := 0.
    [i < (self oopSize: stk)] whileTrue: [self ctxAtPut: c i: k v: (self oopAt: stk i: i). i := i + 1. k := k + 1].
    self ctxAtPut: c i: self cSp v: (self stInt: k).
    [k < (self oopSize: c)] whileTrue: [self ctxAtPut: c i: k v: (Lisp at: ''st-nil''). k := k + 1].
    self ctxEscape: c.
    ^Lisp call: ''ctx-touch!'' with: c
  ]
  SysRtInterp class >> optDeoptPrim: argc [
    <lisp: ''opt-deopt-prim!''>
    | frames need i f dc |
    frames := self arg: argc i: 3.
    need := 512.
    i := 0.
    (argc = 3 and: [(Lisp call: ''ptr-array?'' with: frames) and: [((self oopSize: frames) >= 1) and: [(self oopSize: frames) <= self optDeoptMaxFrames]]]) ifTrue: [[i < (self oopSize: frames)] whileTrue: [f := self oopAt: frames i: i. dc := Lisp call: ''find-class'' with: ''DeoptClosure''. (i > 0 and: [(Lisp call: ''ptr-array?'' with: f) and: [((self oopSize: f) >= 5) and: [(self isPtr: (self oopAt: f i: 0)) and: [(self oopClass: (self oopAt: f i: 0)) = (Lisp at: ''cls-method'')]]]]) ifTrue: [need := need + (8 * ((((3 + self cFixed) + (self methNargs: (self oopAt: f i: 0))) + (self methNtemps: (self oopAt: f i: 0))) + (self methStack: (self oopAt: f i: 0))))]. ((Lisp call: ''ptr-array?'' with: f) and: [((self oopSize: f) >= 5) and: [(Lisp call: ''ptr-array?'' with: (self oopAt: f i: 3)) and: [(Lisp call: ''ptr-array?'' with: (self oopAt: f i: 4)) and: [dc]]]]) ifTrue: [need := need + (48 * ((self optDclosureCount: (self oopAt: f i: 3) dc: dc) + (self optDclosureCount: (self oopAt: f i: 4) dc: dc)))]. i := i + 1]. Lisp call: ''gc-ensure!'' with: need. ^self optDeoptChecked: argc].
    ^0
  ]
  SysRtInterp class >> optDeoptChecked: argc [
    <lisp: ''opt-deopt-checked!''>
    "table des contextes de la désoptimisation, hors du tas, sans point sûr jusqu''''à la fin de la primitive"
    <barrier>
    <var: #prev type: ''Oop''>
    <var: #c2 type: ''Oop''>
    <var: #c type: ''Oop''>
    | rcv ctx above frames ok i dc prev n f c c2 |
    rcv := self arg: argc i: 0.
    ctx := self arg: argc i: 1.
    above := self arg: argc i: 2.
    frames := self arg: argc i: 3.
    ok := 1.
    i := 0.
    dc := Lisp call: ''find-class'' with: ''DeoptClosure''.
    ok := rcv = (Lisp at: ''st-smirror'') and: [((Lisp at: ''st-smirror'') ~= 0) and: [(self isPtr: ctx) and: [((self oopClass: ctx) = (Lisp at: ''cls-context'')) and: [(self isPtr: (self oopAt: ctx i: self cMethod)) and: [((self oopClass: (self oopAt: ctx i: self cMethod)) = (Lisp at: ''cls-method'')) and: [above = (Lisp at: ''st-nil'') ifTrue: [self isOptInChain: (Lisp at: ''ip-ctx'') c: ctx] ifFalse: [(self isPtr: above) and: [((self oopClass: above) = (Lisp at: ''cls-context'')) and: [(self oopAt: above i: self cSender) = ctx]]]]]]]]].
    [ok and: [i < (self oopSize: frames)]] whileTrue: [ok := self isOptFrameOk: frames i: i ctx: ctx insend: (above ~= (Lisp at: ''st-nil'') or: [i < ((self oopSize: frames) - 1)]) dc: dc. i := i + 1].
    ok ifTrue: [prev := ctx. n := self oopSize: frames. above = (Lisp at: ''st-nil'') ifTrue: [Lisp call: ''st-irq-unwinding!'' with: (Lisp at: ''ip-ctx'') with: ctx]. self optFrameFill: ctx f: (self oopAt: frames i: 0). Memory at: (Lisp at: ''opt-deopt-ctxs'') + (0 * 8) put: ctx. i := 1. [i < n] whileTrue: [f := self oopAt: frames i: i. c := self newContext: (self oopAt: f i: 0) rcv: (self oopAt: f i: 2) sender: prev outer: ((self isOptBlockFrame: f) ifTrue: [(Memory at: (Lisp at: ''opt-deopt-ctxs'') + ((self optOuterIndex: f) * 8)) as: ''Oop''] ifFalse: [(Lisp at: ''st-nil'')]). self optFrameFill: c f: f. Memory at: (Lisp at: ''opt-deopt-ctxs'') + (i * 8) put: c. prev := (c) as: ''Oop''. i := i + 1]. dc ifTrue: [i := 0. [i < n] whileTrue: [c2 := (Memory at: (Lisp at: ''opt-deopt-ctxs'') + (i * 8)) as: ''Oop''. self optClosuresFill: c2 k0: self cFixed k1: (self intVal: (self oopAt: c2 i: self cSp)) dc: dc. i := i + 1]]. Lisp at: ''opt-deopts'' put: (Lisp at: ''opt-deopts'') + 1. above = (Lisp at: ''st-nil'') ifTrue: [self ctxLoad: prev. ^1]. self ctxAtPut: above i: self cSender v: prev. Lisp call: ''ctx-touch!'' with: above. ^self primReturn: argc v: prev].
    ^0
  ]
  SysRtInterp class >> isOptInChain: from c: c [
    <lisp: ''opt-in-chain?''>
    <inline>
    <var: #x type: ''Oop''>
    <arg: #from type: ''Oop''>
    <arg: #c type: ''Oop''>
    | x found |
    x := from.
    found := 0.
    [found not and: [(self isPtr: x) and: [x ~= (Lisp at: ''st-nil'')]]] whileTrue: [x = c ifTrue: [found := 1] ifFalse: [x := self oopAt: x i: self cSender]].
    ^found
  ]
  SysRtInterp class >> isOptIvarOk: o i: i [
    <lisp: ''opt-ivar-ok?''>
    <inline>
    <arg: #o type: ''Oop''>
    ^(self isPtr: o) and: [((self oopFmt: o) = self fmtPtr) and: [i < (self oopSize: o)]]
  ]
  SysRtInterp class >> optIvarAt: o i: i [
    <lisp: ''opt-ivar-at''>
    <returns: ''Oop''>
    <arg: #o type: ''Oop''>
    (self isOptIvarOk: o i: i) ifTrue: [^self oopAt: o i: i].
    ^(self optIvarBad) as: ''Oop''
  ]
  SysRtInterp class >> optIvarBad [
    <lisp: ''opt-ivar-bad''>
    <inline>
    self stFail: ''PUSH_IVAR_OF: no such instance variable''
  ]
  SysRtInterp class >> optIvarAtPut: o i: i v: v [
    <lisp: ''opt-ivar-at-put!''>
    <arg: #o type: ''Oop''>
    <arg: #v type: ''Oop''>
    ((self isOptIvarOk: o i: i) and: [(i < (Lisp call: ''class-fixed'' with: (self oopClass: o))) and: [(Lisp call: ''runtime-field?'' with: o with: i with: v) not]]) ifTrue: [self barrier: o. ^self oopAtPut: o i: i v: v].
    ^self stFail: ''STORE_IVAR_OF: no such writable instance variable''
  ]
  SysRtInterp class >> isOptSymbols: a [
    <lisp: ''opt-symbols?''>
    <arg: #a type: ''Oop''>
    | i ok x |
    i := 0.
    ok := 1.
    [ok and: [i < (self oopSize: a)]] whileTrue: [x := self oopAt: a i: i. ((self isPtr: x) and: [(self oopClass: x) = (Lisp at: ''cls-symbol'')]) not ifTrue: [ok := 0]. i := i + 1].
    ^ok
  ]
  SysRtInterp class >> isImm: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^o bitAnd: 3
  ]
  SysRtInterp class >> oopFmt: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(Memory at: o + 16) bitAnd: 3
  ]
  SysRtInterp class >> oopAt: o i: i [
    <inline>
    <arg: #o type: ''Oop''>
    <returns: ''Oop''>
    ^(Memory at: o + ((i + 3) * 8)) as: ''Oop''
  ]
  SysRtInterp class >> stBool: b [
    <inline>
    <returns: ''Oop''>
    ^b ifTrue: [Lisp at: ''st-true''] ifFalse: [Lisp at: ''st-false'']
  ]
  SysRtInterp class >> isPtr: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(o bitAnd: 3) not
  ]
  SysRtInterp class >> isInt: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^o bitAnd: 1
  ]
  SysRtInterp class >> oopByteAt: o i: i [
    <inline>
    <arg: #o type: ''Oop''>
    ^Memory u8At: (o + 24) + i
  ]
  SysRtInterp class >> ctxAtPut: o i: i v: v [
    <inline>
    <barrier>
    <arg: #o type: ''Oop''>
    <arg: #v type: ''Oop''>
    ^Memory at: o + ((i + 3) * 8) put: v
  ]
  SysRtInterp class >> max: a b: b [
    <inline>
    ^a > b ifTrue: [a] ifFalse: [b]
  ]
  SysRtInterp class >> intVal: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^o >> 1
  ]
  SysRtInterp class >> arg: argc i: i [
    <inline>
    <returns: ''Oop''>
    ^self oopAt: (Lisp at: ''ip-ctx'') i: (self argSlot: argc i: i)
  ]
  SysRtInterp class >> argSlot: argc i: i [
    <inline>
    ^(Lisp at: ''ip-sp'') - ((argc - i) + 1)
  ]
  SysRtInterp class >> push: v [
    <inline>
    <arg: #v type: ''Oop''>
    self ctxAtPut: (Lisp at: ''ip-ctx'') i: (Lisp at: ''ip-sp'') v: v.
    Lisp at: ''ip-sp'' put: (Lisp at: ''ip-sp'') + 1
  ]
  SysRtInterp class >> oopSize: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(Memory at: o + 16) >> 8
  ]
  SysRtInterp class >> min: a b: b [
    <inline>
    ^a < b ifTrue: [a] ifFalse: [b]
  ]
  SysRtInterp class >> isFloat: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(o bitAnd: 7) = 2
  ]
  SysRtInterp class >> oopClass: o [
    <inline>
    <arg: #o type: ''Oop''>
    <returns: ''Oop''>
    ^(o bitAnd: 3) = 0 ifTrue: [(Memory at: o) as: ''Oop''] ifFalse: [(o bitAnd: 1) = 1 ifTrue: [Lisp at: ''cls-smallint''] ifFalse: [Lisp at: ''cls-smallfloat'']]
  ]
  SysRtInterp class >> oopByteAtPut: o i: i v: v [
    <inline>
    <arg: #o type: ''Oop''>
    ^Memory u8At: (o + 24) + i put: v
  ]
  SysRtInterp class >> stInt: n [
    <inline>
    <returns: ''Oop''>
    ^((n << 1) bitOr: 1) as: ''Oop''
  ]
  SysRtInterp class >> primReturn: argc v: v [
    <inline>
    <arg: #v type: ''Oop''>
    Lisp at: ''ip-sp'' put: (Lisp at: ''ip-sp'') - (argc + 1).
    self push: v.
    ^1
  ]
  SysRtInterp class >> opJumpTrue [ <constant> ^22 ]
  SysRtInterp class >> opPushNil [ <constant> ^1 ]
  SysRtInterp class >> opStoreTemp [ <constant> ^9 ]
  SysRtInterp class >> opIntArith [ <constant> ^33 ]
  SysRtInterp class >> ctxFreeMax [ <constant> ^64 ]
  SysRtInterp class >> opStoreIvar [ <constant> ^10 ]
  SysRtInterp class >> opDup [ <constant> ^14 ]
  SysRtInterp class >> optDeadJit [ <constant> ^-1 ]
  SysRtInterp class >> cMethod [ <constant> ^3 ]
  SysRtInterp class >> mcSize [ <constant> ^2048 ]
  SysRtInterp class >> opIrqReturn [ <constant> ^24 ]
  SysRtInterp class >> primBlockValue [ <constant> ^100 ]
  SysRtInterp class >> cRcv [ <constant> ^4 ]
  SysRtInterp class >> opPop [ <constant> ^13 ]
  SysRtInterp class >> metaEscaped [ <constant> ^128 ]
  SysRtInterp class >> opSuperSend [ <constant> ^16 ]
  SysRtInterp class >> mLits [ <constant> ^3 ]
  SysRtInterp class >> clsThis [ <constant> ^5 ]
  SysRtInterp class >> quickGetter [ <constant> ^-2 ]
  SysRtInterp class >> opReturnHome [ <constant> ^27 ]
  SysRtInterp class >> cPc [ <constant> ^1 ]
  SysRtInterp class >> opStoreGlobal [ <constant> ^11 ]
  SysRtInterp class >> opReturnTop [ <constant> ^17 ]
  SysRtInterp class >> opBlockReturn [ <constant> ^19 ]
  SysRtInterp class >> cSp [ <constant> ^2 ]
  SysRtInterp class >> quickSetter [ <constant> ^-1000 ]
  SysRtInterp class >> opStoreOuter [ <constant> ^12 ]
  SysRtInterp class >> opJump [ <constant> ^20 ]
  SysRtInterp class >> cFixed [ <constant> ^6 ]
  SysRtInterp class >> opStoreIvarOf [ <constant> ^31 ]
  SysRtInterp class >> optDeoptMaxFrames [ <constant> ^64 ]
  SysRtInterp class >> opPushLit [ <constant> ^4 ]
  SysRtInterp class >> cSender [ <constant> ^0 ]
  SysRtInterp class >> spCacheSize [ <constant> ^256 ]
  SysRtInterp class >> opDiscardReturn [ <constant> ^25 ]
  SysRtInterp class >> opPushOuter [ <constant> ^8 ]
  SysRtInterp class >> opTestClass [ <constant> ^29 ]
  SysRtInterp class >> opSendSpecial [ <constant> ^28 ]
  SysRtInterp class >> opPushFalse [ <constant> ^3 ]
  SysRtInterp class >> opPushTrue [ <constant> ^2 ]
  SysRtInterp class >> mJit [ <constant> ^11 ]
  SysRtInterp class >> opPushSelf [ <constant> ^0 ]
  SysRtInterp class >> opSend [ <constant> ^15 ]
  SysRtInterp class >> opPushGlobal [ <constant> ^7 ]
  SysRtInterp class >> opReturnSelf [ <constant> ^18 ]
  SysRtInterp class >> mPrim [ <constant> ^7 ]
  SysRtInterp class >> opSendArith [ <constant> ^26 ]
  SysRtInterp class >> mCode [ <constant> ^4 ]
  SysRtInterp class >> fmtPtr [ <constant> ^0 ]
  SysRtInterp class >> quickConst [ <constant> ^-1000000 ]
  SysRtInterp class >> opPushContext [ <constant> ^32 ]
  SysRtInterp class >> cOuter [ <constant> ^5 ]
  SysRtInterp class >> quickSelf [ <constant> ^-1 ]
  SysRtInterp class >> opPushTemp [ <constant> ^5 ]
  SysRtInterp class >> opPushBlock [ <constant> ^23 ]
  SysRtInterp class >> opPushIvar [ <constant> ^6 ]
  SysRtInterp class >> opJumpFalse [ <constant> ^21 ]
  SysRtInterp class >> opPushIvarOf [ <constant> ^30 ]
  "stepping? et prof-counting? (59-step, 57-profile) : 0 tant que tiennent les invariants
   inv-no-stepping et inv-no-profiler (17-invariants), écrits comme le Lisp ; SysCompiler plie le fait
   tant qu''il tient ; à la rupture, RuntimeInvariant>>break: renvoie les fonctions qui en dépendent vers leur version désoptimisée (nom@deopt)
   (SysRuntime invariantDependents), qui lisent alors le drapeau"
  SysRtInterp class >> stepping [
    <inline>
    <invariant: ''inv-no-stepping''>
    ^(Lisp at: ''inv-no-stepping'') ifTrue: [0] ifFalse: [(Lisp at: ''step-proc'') as: ''Word'']
  ]
  SysRtInterp class >> profCounting [
    <inline>
    <invariant: ''inv-no-profiler''>
    ^(Lisp at: ''inv-no-profiler'') ifTrue: [0] ifFalse: [Lisp at: ''prof-counting'']
  ]
  SysRtInterp class >> methNargs: m [
    <inline>
    <arg: #m type: ''Oop''>
    ^self intVal: (self oopAt: m i: 0)
  ]
  SysRtInterp class >> methNtemps: m [
    <inline>
    <arg: #m type: ''Oop''>
    ^self intVal: (self oopAt: m i: 1)
  ]
  SysRtInterp class >> methStack: m [
    <inline>
    <arg: #m type: ''Oop''>
    ^self intVal: (self oopAt: m i: 2)
  ]
  SysRtInterp class >> methLits: m [
    <inline>
    <arg: #m type: ''Oop''>
    <returns: ''Oop''>
    ^self oopAt: m i: 3
  ]
  SysRtInterp class >> methCode: m [
    <inline>
    <arg: #m type: ''Oop''>
    <returns: ''Oop''>
    ^self oopAt: m i: 4
  ]
  SysRtInterp class >> methSel: m [
    <inline>
    <arg: #m type: ''Oop''>
    <returns: ''Oop''>
    ^self oopAt: m i: 5
  ]
  SysRtInterp class >> methOwner: m [
    <inline>
    <arg: #m type: ''Oop''>
    <returns: ''Oop''>
    ^self oopAt: m i: 6
  ]
  SysRtInterp class >> methPrim: m [
    <inline>
    <arg: #m type: ''Oop''>
    ^self intVal: (self oopAt: m i: 7)
  ]
  SysRtInterp class >> isFitsInt: r [
    <inline>
    ^((r << 1) >> 1) = r
  ]
  SysRtInterp class >> isFrozen: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(self isPtr: o) and: [(Memory at: o + 16) bitAnd: 8]
  ]
  SysRtInterp class >> isFwdReplaced: v [
    <inline>
    <arg: #v type: ''Oop''>
    ^(self isPtr: v) and: [(Memory at: v + 16) bitAnd: 32]
  ]
  SysRtInterp class >> isYoung: v [
    <inline>
    <arg: #v type: ''Oop''>
    ^(v >= (Lisp at: ''nur-lo'')) and: [(v < (Lisp at: ''nur-hi'')) and: [self isPtr: v]]
  ]
  SysRtInterp class >> fwd: v [
    <inline>
    <arg: #v type: ''Oop''>
    <returns: ''Oop''>
    ^(Lisp at: ''fwd-live'') ifTrue: [(Lisp call: ''fwd-chase'' with: v) as: ''Oop''] ifFalse: [v]
  ]
  SysRtInterp class >> barrier: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^((Memory at: o + 16) bitAnd: 72) ifTrue: [Lisp call: ''barrier-hit!'' with: o] ifFalse: [0]
  ]
  SysRtInterp class >> oopAtPut: o i: i v: v [
    <inline>
    <barrier>
    <arg: #o type: ''Oop''>
    <arg: #v type: ''Oop''>
    | p |
    p := o + (24 + (8 * i)).
    Memory at: p put: v.
    ^Lisp call: ''wb-at!'' with: o with: p with: v
  ]
  SysRtInterp class >> run [
    <lisp: ''run!''>
    <returns: ''Oop''>
    | savedDone result epoch |
    Lisp at: ''run-level'' put: (Lisp at: ''run-level'') + 1.
    Lisp call: ''root-add!'' with: (Lisp at: ''run-result'').
    savedDone := (Lisp at: ''run-done'').
    result := 0.
    epoch := (Lisp at: ''run-epoch'').
    Lisp at: ''run-done'' put: (Lisp at: ''st-abort'') ~= 0.
    Lisp at: ''run-result'' put: 0.
    [(Lisp at: ''run-done'') not] whileTrue: [Lisp at: ''run-break'' put: 0. ((Lisp at: ''op-hooked'') or: [(Lisp at: ''prof-on'')]) ifTrue: [Lisp call: ''run-hooked!''] ifFalse: [Lisp call: ''run-fast!'']].
    result := self takeRunResult.
    Lisp at: ''run-done'' put: (savedDone or: [((Lisp at: ''st-abort'') ~= 0) or: [epoch ~= (Lisp at: ''run-epoch'')]]).
    Lisp at: ''run-break'' put: ((Lisp at: ''run-done'') or: [((Lisp at: ''op-hooked'')) or: [(Lisp at: ''prof-on'')]]).
    Lisp at: ''run-result'' put: (Lisp call: ''root-pop!'').
    epoch ~= (Lisp at: ''run-epoch'') ifTrue: [Lisp at: ''run-result'' put: result].
    (Lisp at: ''st-abort'') = 2 ifTrue: [Lisp at: ''st-abort'' put: 0. result := (Lisp at: ''st-nil'')].
    Lisp at: ''run-level'' put: (Lisp at: ''run-level'') - 1.
    ^result
  ]
  "résultat de la boucle, relu hors de run : finish-return! l''écrit juste avant d''arrêter la boucle,
   sans point sûr entre les deux (Lisp : declare gc-transient) ; relu dans run, le vérificateur le
   tiendrait pour périmé après run-fast!"
  SysRtInterp class >> finishReturn: v [
    <lisp: ''finish-return!''>
    <inline>
    (Lisp call: ''do-return!'' with: v) ifTrue: [Lisp at: ''run-result'' put: v. Lisp at: ''run-done'' put: 1. Lisp at: ''run-break'' put: 1].
    ^0
  ]
  SysRtInterp class >> probeContextRefused: _ctx _meta: _meta [
    <lisp: ''probe-context-refused!''>
    <noinline>
    "point de sonde (16-probes.lisp) : appelé, jamais inliné ; une sonde change son entrée en saut"
    ^0
  ]
  SysRtInterp class >> takeRunResult [
    <noinline>
    <returns: ''Oop''>
    ^Lisp at: ''run-result''
  ]

  SysRtInterp class >> stRunMethod: m rcv: rcv [
    <lisp: ''st-run-method''>
    <returns: ''Oop''>
    | c r |
    c := Lisp call: ''new-context'' with: m with: rcv with: (Lisp at: ''st-nil'') with: (Lisp at: ''st-nil'').
    Lisp call: ''run-outer-push!''.
    Lisp call: ''ctx-load!'' with: c.
    self profileRunEnter.
    r := Lisp call: ''run!''.
    self profileRunLeave.
    Lisp call: ''run-outer-pop!''.
    ^r
  ]
  SysRtInterp class >> profileRunEnter [
    <lisp: ''profile-run-enter!''>

  ]
  SysRtInterp class >> profileRunLeave [
    <lisp: ''profile-run-leave!''>

  ]

]' ]
  "31-stjit.lisp : JIT des méthodes (traduction des méthodes en texte Lisp compilé par le service, cache en ligne, profils des envois) ; étape 8 (#308) ; op-h-jit ajoutée à l'étape 10c (#310 : appel indirect par un local) ; le texte produit reste du Lisp jusqu'à l'étape 10"
  SysRuntime class >> jitSource [ ^'SysModule subclass: SysRtJit [
  SysRtJit class >> stjitConfigure: n [
    <lisp: ''stjit-configure!''>
    Lisp at: ''stjit-threshold'' put: (n > 0 ifTrue: [n - 1] ifFalse: [self stjitDefaultThreshold])
  ]
  SysRtJit class >> stjitTrapInit [
    <lisp: ''stjit-trap-init!''>
    Lisp at: ''stjit-arena'' put: (SysRtBase xmalloc: (self stjitArenaMask + 1) + 8192).
    Lisp at: ''stjit-orig'' put: (Sys op: 63 p1: 0 l1: 0 p2: 0 l2: 0).
    Lisp at: ''stjit-trap'' put: (SysRtBase xmalloc: 65536).
    ^Memory fill: (Lisp at: ''stjit-trap'') words: 8192 with: -1
  ]
  SysRtJit class >> stjitEnter: m [
    <lisp: ''stjit-enter!''>
    <arg: #m type: ''Oop''>
    Lisp at: ''ip-jit'' put: -2 - (self intVal: (self oopAt: m i: self mJit)).
    Lisp at: ''ip-code'' put: (Lisp at: ''stjit-trap'')
  ]
  SysRtJit class >> stjitStart [
    <lisp: ''stjit-start''>
    (Lisp at: ''stjit-threshold'') = 0 ifTrue: [^1 << 60].
    ^(Lisp at: ''stjit-threshold'')
  ]
  SysRtJit class >> stjitCount: m j: j [
    <lisp: ''stjit-count!''>
    <arg: #m type: ''Oop''>
    (self isPtr: (j as: ''Oop'')) ifTrue: [self oopAtPut: m i: self mJit v: (self stInt: (self stjitStart)). ^0].
    j = 3 ifTrue: [(Lisp at: ''stjit-threshold'') = 0 ifTrue: [self oopAtPut: m i: self mJit v: (self stInt: (self stjitStart)). ^0]. ^self stjitCompile: m].
    ^0
  ]
  SysRtJit class >> stjitLoop [
    <lisp: ''stjit-loop!''>
    | m j e |
    m := self oopAt: (Lisp at: ''ip-ctx'') i: self cMethod.
    "état du JIT de la méthode : un entier tagué (compte, ou -2 - entrée) ou nil"
    j := (self oopAt: m i: self mJit) as: ''Word''.
    ((j bitAnd: 1) and: [j > 3]) ifTrue: [^self ctxAtPut: m i: self mJit v: ((j - 2) as: ''Oop'')].
    e := self stjitCount: m j: j.
    e ifTrue: [Lisp at: ''ip-jit'' put: e. Lisp at: ''ip-code'' put: (Lisp at: ''stjit-trap''). ^0].
    ^0
  ]
  SysRtJit class >> stjitZone: e [
    <lisp: ''stjit-zone''>
    ^(4 * (e - (Lisp at: ''stjit-orig''))) bitAnd: (self stjitArenaMask - 31)
  ]
  SysRtJit class >> stjitProfNew: e [
    <lisp: ''stjit-prof-new!''>
    | n p i a c |
    n := (Lisp at: ''stjit-sites'').
    p := 0.
    i := 0.
    (Lisp at: ''stjit-prof-index'') = 0 ifTrue: [Lisp at: ''stjit-prof-index'' put: (SysRtBase hashNew: 0)].
    ((Lisp at: ''stjit-profiles'') = 0 or: [(Lisp at: ''stjit-nprofiles'') >= (self oopSize: (Lisp at: ''stjit-profiles''))]) ifTrue: [a := Lisp call: ''array-new'' with: ((Lisp at: ''stjit-profiles'') ifTrue: [2 * (self oopSize: (Lisp at: ''stjit-profiles''))] ifFalse: [1024]). (Lisp at: ''stjit-profiles'') ifTrue: [Lisp call: ''copy-elements!'' with: a with: 0 with: (Lisp at: ''stjit-profiles'') with: 0 with: (Lisp at: ''stjit-nprofiles'')]. Lisp at: ''stjit-profiles'' put: a].
    p := Lisp call: ''array-new'' with: 2 + ((Lisp at: ''stjit-prof-site'') * n).
    self ctxAtPut: p i: 0 v: (self stInt: e).
    self ctxAtPut: p i: 1 v: (self stInt: n).
    [i < n] whileTrue: [self ctxAtPut: p i: 2 + ((Lisp at: ''stjit-prof-site'') * i) v: (self stInt: (Memory at: (Lisp at: ''stjit-site-pcs'') + (i * 8))). self ctxAtPut: p i: 3 + ((Lisp at: ''stjit-prof-site'') * i) v: (self stInt: 0). i := i + 1].
    self oopAtPut: (Lisp at: ''stjit-profiles'') i: (Lisp at: ''stjit-nprofiles'') v: p.
    SysRtBase hashPut: (Lisp at: ''stjit-prof-index'') k: e v: (Lisp at: ''stjit-nprofiles'') + 1.
    c := self stjitProfSlot: e.
    c ~= 0 ifTrue: [Memory at: c put: e. Memory at: c + 8 put: (Lisp at: ''stjit-nprofiles'')].
    Lisp at: ''stjit-nprofiles'' put: (Lisp at: ''stjit-nprofiles'') + 1
  ]
  SysRtJit class >> stjitProfilesForget [
    <lisp: ''stjit-profiles-forget!''>
    Lisp at: ''stjit-profiles'' put: 0.
    Lisp at: ''stjit-nprofiles'' put: 0.
    Lisp at: ''stjit-prof-index'' put: 0.
    (Lisp at: ''opt-hits'') ifTrue: [Memory fill: (Lisp at: ''opt-hits'') + 524288 words: 65536 with: 0]
  ]
  "case du cache direct des profils (e -> indice), placé après la table des compteurs de
   l''optimiseur (opt-hits : 2^16 mots, puis 2^15 cases [e][indice]) ; 0 sans optimiseur"
  SysRtJit class >> stjitProfSlot: e [
    <lisp: ''stjit-prof-slot''>
    (Lisp at: ''opt-hits'') = 0 ifTrue: [^0].
    ^(Lisp at: ''opt-hits'') + 524288 + ((e bitAnd: 32767) << 4)
  ]
  SysRtJit class >> stjitProfileAt: e [
    <lisp: ''stjit-profile-at''>
    "le profil (un Array), ou 0 : par le cache direct, sinon par la table (qui rend l''indice plus un ;
     0 : absent), dont le résultat entre dans le cache"
    | c k |
    (Lisp at: ''stjit-prof-index'') = 0 ifTrue: [^0].
    c := self stjitProfSlot: e.
    (c ~= 0 and: [(Memory at: c) = e]) ifTrue: [^(self oopAt: ((Lisp at: ''stjit-profiles'') as: ''Oop'') i: (Memory at: c + 8)) as: ''Word''].
    k := SysRtBase hashGet: (Lisp at: ''stjit-prof-index'') k: e.
    k = 0 ifTrue: [^0].
    c ~= 0 ifTrue: [Memory at: c put: e. Memory at: c + 8 put: k - 1].
    ^(self oopAt: ((Lisp at: ''stjit-profiles'') as: ''Oop'') i: k - 1) as: ''Word''
  ]
  SysRtJit class >> stjitProfNote: ej ic: ic cls: cls [
    <lisp: ''stjit-prof-note!''>
    <arg: #cls type: ''Oop''>
    <var: #p type: ''Oop''>
    | p i b n j found |
    p := (self stjitProfileAt: ej) as: ''Oop''.
    p ifTrue: [i := (ic - ((Lisp at: ''stjit-arena'') + (self stjitZone: ej))) >> 5. b := 0. n := 0. j := 0. found := 0. (i >= 0 and: [i < (self intVal: (self oopAt: p i: 1))]) ifTrue: [b := 2 + ((Lisp at: ''stjit-prof-site'') * i). n := self intVal: (self oopAt: p i: b + 1). n >= 5 ifTrue: [^0]. [j < n and: [j < 4 and: [found not]]] whileTrue: [(self oopAt: p i: b + (2 + j)) = cls ifTrue: [found := 1]. j := j + 1]. (found not and: [n < 5]) ifTrue: [n < 4 ifTrue: [self oopAtPut: p i: b + (2 + n) v: cls]. ^self ctxAtPut: p i: b + 1 v: (self stInt: n + 1)]. ^0]. ^0].
    ^0
  ]
  SysRtJit class >> stjitProfileOf: m [
    <lisp: ''stjit-profile-of''>
    <arg: #m type: ''Oop''>
    | j |
    j := self oopAt: m i: self mJit.
    ((self isInt: j) and: [(self intVal: j) < -1]) ifTrue: [^self stjitProfileAt: -2 - (self intVal: j)].
    ^0
  ]
  SysRtJit class >> stjitPrim: p argc: argc [
    <lisp: ''stjit-prim!''>
    | g fn |
    g := Memory u8At: (Lisp at: ''prim-direct'') + p.
    (g > 0 and: [((Lisp at: ''fwd-live'') not) and: [(Lisp at: ''vmw-sealed'') not]]) ifTrue: [fn := Memory at: (Lisp at: ''prim-groups'') + (g * 8). ^fn value: p value: argc].
    ^Lisp call: ''do-prim!'' with: p with: argc
  ]
  SysRtJit class >> stjitSend: lit argc: argc super: super2 pc: pc sp: sp ic: ic ej: ej [
    <lisp: ''stjit-send!''>
    <barrier>
    "(barrière : le cache en ligne du site est en mémoire Lisp, hors du tas ; un jeune écrit le note
     dans mc-young, que la collecte mineure vide)"
    <var: #m type: ''Oop''>
    | c moves rcv m cls p fn |
    Lisp at: ''ip-pc'' put: pc.
    Lisp at: ''ip-sp'' put: sp.
    Lisp call: ''gc-check!''.
    "le contexte n''est gardé que pour une comparaison, valable tant que gc-moves n''a pas changé"
    c := (Lisp at: ''ip-ctx'') as: ''Word''.
    moves := (Lisp at: ''gc-moves'').
    ic ifTrue: [rcv := self oopAt: (c as: ''Oop'') i: sp - (argc + 1). m := 0 as: ''Oop''. cls := self oopClass: rcv. ((Memory at: ic) = cls and: [((Memory at: ic + 8) = ej) and: [(Memory at: ic + 24) = (Lisp at: ''mc-epoch'')]]) ifTrue: [m := (Memory at: ic + 16) as: ''Oop''] ifFalse: [m := (Lisp call: ''lookup'' with: cls with: (self oopAt: (Lisp at: ''ip-lits'') i: lit)) as: ''Oop''. self stjitProfNote: ej ic: ic cls: cls. m > 0 ifTrue: [((self isYoung: cls) or: [self isYoung: m]) ifTrue: [Lisp at: ''mc-young'' put: 1]. Memory at: ic put: cls. Memory at: ic + 8 put: ej. Memory at: ic + 16 put: m. Memory at: ic + 24 put: (Lisp at: ''mc-epoch'')]]. m = 0 ifTrue: [Lisp call: ''send-dnu!'' with: (self oopAt: (Lisp at: ''ip-lits'') i: lit) with: argc with: rcv] ifFalse: [m = -1 ifTrue: [Lisp call: ''fwd-fix-stack!'' with: argc + 1. Lisp call: ''send!'' with: (self oopAt: (Lisp at: ''ip-lits'') i: lit) with: argc with: 0] ifFalse: [p := self methPrim: m. p = 0 ifTrue: [self stjitActivate: m argc: argc] ifFalse: [p < 0 ifTrue: [self profCounting ifTrue: [Lisp call: ''prof-call!'' with: m]. Lisp call: ''quick!'' with: p with: argc with: rcv with: m] ifFalse: [Lisp at: ''prim-method'' put: m. (self profCounting ifTrue: [Lisp call: ''prof-prim!'' with: m with: p with: argc] ifFalse: [self stjitPrim: p argc: argc]) ifTrue: [0] ifFalse: [Lisp call: ''prim-failed!'' with: argc]]]]]] ifFalse: [Lisp call: ''send!'' with: (self oopAt: (Lisp at: ''ip-lits'') i: lit) with: argc with: super2].
    (Lisp at: ''ip-ctx'') = c ifTrue: [^(Lisp at: ''run-done'') or: [((Lisp at: ''ip-pc'') ~= pc) or: [((Lisp at: ''gc-moves'') ~= moves) or: [(Lisp at: ''ip-code'') ~= (Lisp at: ''stjit-trap'')]]]].
    ((Lisp at: ''ip-code'') = (Lisp at: ''stjit-trap'') and: [((Lisp at: ''run-done'') not) and: [((Lisp at: ''stjit-nest'') < self stjitMaxNest) and: [(self oopAt: (Lisp at: ''ip-ctx'') i: self cSender) = c]]]) ifTrue: [Lisp at: ''stjit-nest'' put: (Lisp at: ''stjit-nest'') + 1. fn := (Lisp at: ''ip-jit''). fn value. Lisp at: ''stjit-nest'' put: (Lisp at: ''stjit-nest'') - 1].
    ^(Lisp at: ''run-done'') or: [((Lisp at: ''ip-ctx'') ~= c) or: [((Lisp at: ''ip-pc'') ~= pc) or: [((Lisp at: ''gc-moves'') ~= moves) or: [(Lisp at: ''ip-code'') ~= (Lisp at: ''stjit-trap'')]]]]
  ]
  "prof-counting? (57-profile) : 0 tant que tient l''invariant inv-no-profiler (17-invariants), comme dans
   SysRtInterp ; RuntimeInvariant>>break: renvoie ses dépendants vers leur version désoptimisée"
  SysRtJit class >> profCounting [
    <inline>
    <invariant: ''inv-no-profiler''>
    ^(Lisp at: ''inv-no-profiler'') ifTrue: [0] ifFalse: [Lisp at: ''prof-counting'']
  ]
  SysRtJit class >> stepping [
    <inline>
    <invariant: ''inv-no-stepping''>
    ^(Lisp at: ''inv-no-stepping'') ifTrue: [0] ifFalse: [(Lisp at: ''step-proc'') as: ''Word'']
  ]
  SysRtJit class >> stjitActivate: m argc: argc [
    <lisp: ''stjit-activate!''>
    <arg: #m type: ''Oop''>
    <var: #o type: ''Oop''>
    | base nt n rcv o caNext j j2 |
    self profCounting ifTrue: [Lisp call: ''prof-call!'' with: m].
    base := (Lisp at: ''ip-sp'') - argc.
    nt := (self intVal: (self oopAt: m i: self mNargs)) + (self intVal: (self oopAt: m i: self mNtemps)).
    n := self cFixed + (nt + (self intVal: (self oopAt: m i: self mStack))).
    rcv := self oopAt: (Lisp at: ''ip-ctx'') i: base - 1.
    o := 0 as: ''Oop''.
    n < (Lisp at: ''ctx-free-max'') ifTrue: [o := (Memory at: (Lisp at: ''ctx-free'') + (n * 8)) as: ''Oop''].
    o ifTrue: [caNext := (self oopAt: o i: self cSender) as: ''Word''. Memory at: (Lisp at: ''ctx-free'') + (n * 8) put: (caNext = (Lisp at: ''st-nil'') ifTrue: [0] ifFalse: [caNext]). Memory at: o + 16 put: n << 8. Memory fill: o + (8 * (3 + self cFixed)) words: n - self cFixed with: (Lisp at: ''st-nil'')] ifFalse: [o := (Lisp call: ''oop-alloc'' with: (Lisp at: ''cls-context'') with: self fmtPtr with: n) as: ''Oop''].
    Lisp at: ''ip-sp'' put: base - 1.
    Lisp call: ''ctx-save!''.
    self ctxAtPut: o i: self cSender v: (Lisp at: ''ip-ctx'').
    self ctxAtPut: o i: self cPc v: (1 as: ''Oop'').
    self ctxAtPut: o i: self cSp v: (self stInt: self cFixed + nt).
    self ctxAtPut: o i: self cMethod v: m.
    self ctxAtPut: o i: self cRcv v: rcv.
    self ctxAtPut: o i: self cOuter v: (Lisp at: ''st-nil'').
    Memory copyTo: o + (8 * (3 + self cFixed)) from: (Lisp at: ''ip-ctx'') + (8 * (3 + base)) count: 8 * argc.
    j := (self oopAt: m i: self mJit) as: ''Word''.
    ((j bitAnd: 1) and: [j > 3]) ifTrue: [self ctxAtPut: m i: self mJit v: ((j - 2) as: ''Oop'')] ifFalse: [j > -1 ifTrue: [self stjitCount: m j: j] ifFalse: [(Lisp at: ''opt-threshold'') ifTrue: [Lisp call: ''opt-sample!'' with: m with: j]]].
    Lisp at: ''ip-ctx'' put: o.
    Lisp call: ''ctx-touch!'' with: o.
    Lisp at: ''ip-pc'' put: 0.
    Lisp at: ''ip-sp'' put: self cFixed + nt.
    Lisp at: ''ip-lits'' put: (self oopAt: m i: self mLits).
    j2 := (self oopAt: m i: self mJit) as: ''Word''.
    j2 < -1 ifTrue: [Lisp at: ''ip-jit'' put: -2 - (self intVal: (j2 as: ''Oop'')). Lisp at: ''ip-code'' put: (Lisp at: ''stjit-trap''). ^0].
    Lisp at: ''ip-code'' put: (self oopAt: m i: self mCode) + 24
  ]
  SysRtJit class >> sjIntSlow: x next: next d: d [
    <lisp: ''sj-int-slow!''>
    self sj: '' (set! ip-sp ''.
    self sjn: (Lisp at: ''stjit-base'') + d.
    self sj: '') (stjit-int-slow! ''.
    self sjn: x.
    self sj: '' ''.
    self sjn: next.
    ^self sj: '') (return 1)''
  ]
  SysRtJit class >> stjitIntSlow: x next: next [
    <lisp: ''stjit-int-slow!''>
    Lisp at: ''ip-pc'' put: next.
    Lisp call: ''gc-check!''.
    ^Lisp call: ''send!'' with: (Lisp call: ''cur-lit'' with: x) with: 1 with: 0
  ]
  SysRtJit class >> stjitNonbool: pc v: v sp: sp [
    <lisp: ''stjit-nonbool!''>
    Lisp at: ''ip-sp'' put: sp.
    ^Lisp call: ''must-be-boolean!'' with: v with: pc
  ]
  "fragment de la traduction : au flot de jetons de l''émetteur direct (SysRtAsm), qui n''en garde
   le texte que pour la vérification et la mise au point"
  SysRtJit class >> sj: s [
    <lisp: ''sj!''>
    ^Lisp call: ''stjit-asm-frag'' with: s
  ]
  SysRtJit class >> sjn: n [
    <lisp: ''sjn!''>
    ^Lisp call: ''stjit-asm-num'' with: n
  ]
  SysRtJit class >> sjKind: i [
    <lisp: ''sj-kind''>
    ^Memory u8At: (Lisp at: ''stjit-kind'') + i
  ]
  SysRtJit class >> sjSet: i k: k x: x [
    <lisp: ''sj-set!''>
    Memory u8At: (Lisp at: ''stjit-kind'') + i put: k.
    ^Memory at: (Lisp at: ''stjit-arg'') + (i * 8) put: x
  ]
  SysRtJit class >> sjStk: i [
    <lisp: ''sj-stk!''>
    self sj: ''(+ c ''.
    self sjn: 8 * ((3 + (Lisp at: ''stjit-base'')) + i).
    ^self sj: '')''
  ]
  SysRtJit class >> sjTemp: x [
    <lisp: ''sj-temp!''>
    self sj: ''(+ c ''.
    self sjn: 8 * ((3 + self cFixed) + x).
    ^self sj: '')''
  ]
  SysRtJit class >> sjLit: x [
    <lisp: ''sj-lit!''>
    self sj: ''(load (+ l ''.
    self sjn: 8 * (x + 3).
    ^self sj: ''))''
  ]
  SysRtJit class >> sjVal: i [
    <lisp: ''sj-val!''>
    | k x |
    k := self sjKind: i.
    x := Memory at: (Lisp at: ''stjit-arg'') + (i * 8).
    k = (Lisp at: ''sk-mem'') ifTrue: [self sj: ''(load ''. self sjStk: i. ^self sj: '')''].
    k = (Lisp at: ''sk-self'') ifTrue: [^self sj: ''s''].
    k = (Lisp at: ''sk-int'') ifTrue: [^self sjn: x].
    k = (Lisp at: ''sk-nil'') ifTrue: [^self sj: ''st-nil''].
    k = (Lisp at: ''sk-true'') ifTrue: [^self sj: ''st-true''].
    k = (Lisp at: ''sk-false'') ifTrue: [^self sj: ''st-false''].
    k = (Lisp at: ''sk-lit'') ifTrue: [^self sjLit: x].
    k = (Lisp at: ''sk-temp'') ifTrue: [(self isSjTcached: x) ifTrue: [self sj: ''tv''. ^self sjn: x]. self sj: ''(load ''. self sjTemp: x. ^self sj: '')''].
    k = (Lisp at: ''sk-ivar'') ifTrue: [self sj: ''(load (+ s ''. self sjn: 8 * (x + 3). ^self sj: ''))''].
    k = (Lisp at: ''sk-reg'') ifTrue: [self sj: ''y''. ^self sjn: i].
    self sj: ''(load (+ ''.
    self sjLit: x.
    ^self sj: '' 32))''
  ]
  SysRtJit class >> sjFlush1: i [
    <lisp: ''sj-flush1!''>
    (self sjKind: i) ~= (Lisp at: ''sk-mem'') ifTrue: [self sj: '' (store ''. self sjStk: i. self sj: '' ''. self sjVal: i. self sj: '')''. ^self sjSet: i k: (Lisp at: ''sk-mem'') x: 0].
    ^0
  ]
  SysRtJit class >> sjFlush: n [
    <lisp: ''sj-flush!''>
    | i |
    i := 0.
    [i < n] whileTrue: [self sjFlush1: i. i := i + 1]
  ]
  SysRtJit class >> sjRefresh [
    <lisp: ''sj-refresh!''>
    self sj: '' (set! c ip-ctx) (set! l ip-lits) (set! s (load (+ c 56)))''.
    ^self sjTreloadAll
  ]
  SysRtJit class >> isSjTcached: x [
    <lisp: ''sj-tcached?''>
    ^(Lisp at: ''stjit-tlocal'') and: [Memory u8At: (Lisp at: ''stjit-tc'') + x]
  ]
  SysRtJit class >> sjTreload: x [
    <lisp: ''sj-treload!''>
    self sj: '' (set! tv''.
    self sjn: x.
    self sj: '' (load ''.
    self sjTemp: x.
    ^self sj: ''))''
  ]
  SysRtJit class >> sjTreloadAll [
    <lisp: ''sj-treload-all!''>
    | x n |
    (Lisp at: ''stjit-tlocal'') ifTrue: [x := 0. n := (Lisp at: ''stjit-base'') - self cFixed. [x < n] whileTrue: [(Memory u8At: (Lisp at: ''stjit-tc'') + x) ifTrue: [self sjTreload: x]. x := x + 1]. ^0].
    ^0
  ]
  SysRtJit class >> sjRegionTemps: j i: i delta: delta [
    <lisp: ''sj-region-temps!''>
    | n x sends pc e op t c |
    (Lisp at: ''stjit-tlocal'') ifTrue: [n := (Lisp at: ''stjit-base'') - self cFixed. x := 0. sends := 0. pc := Memory at: (Lisp at: ''stjit-bs'') + (j * 8). e := Memory at: (Lisp at: ''stjit-be'') + (i * 8). op := 0. [x < n] whileTrue: [Memory at: (Lisp at: ''stjit-treads'') + (x * 8) put: 0. x := x + 1]. [pc < e] whileTrue: [op := self sjByte: pc. op = self opPushTemp ifTrue: [t := self sjByte: pc + 1. t < n ifTrue: [Memory at: (Lisp at: ''stjit-treads'') + (t * 8) put: (Memory at: (Lisp at: ''stjit-treads'') + (t * 8)) + 1]] ifFalse: [(op = self opSend or: [op = self opSuperSend]) ifTrue: [sends := sends + 1]]. pc := pc + (Lisp call: ''op-length'' with: op)]. x := 0. [x < n] whileTrue: [((Memory at: (Lisp at: ''stjit-treads'') + (x * 8)) > 0 and: [(3 * (Memory at: (Lisp at: ''stjit-treads'') + (x * 8))) > (4 * sends)]) ifTrue: [c := Memory u8At: (Lisp at: ''stjit-tc'') + x. Memory u8At: (Lisp at: ''stjit-tc'') + x put: c + delta. (delta > 0 and: [c = 0]) ifTrue: [self sjTreload: x]]. x := x + 1]. ^0].
    ^0
  ]
  SysRtJit class >> sjSync: pc d: d [
    <lisp: ''sj-sync!''>
    self sj: '' (set! ip-pc ''.
    self sjn: pc.
    self sj: '') (set! ip-sp ''.
    self sjn: (Lisp at: ''stjit-base'') + d.
    ^self sj: '')''
  ]
  SysRtJit class >> sjGoto: t _d: _d [
    <lisp: ''sj-goto!''>
    self sj: '' (set! pc ''.
    self sjn: t.
    ^self sj: '')''
  ]
  SysRtJit class >> sjNext: next [
    <lisp: ''sj-next!''>
    (Lisp at: ''stjit-structured'') not ifTrue: [self sj: '' (set! pc ''. self sjn: next. ^self sj: '')''].
    ^0
  ]
  SysRtJit class >> sjBackSp: from t: t d: d [
    <lisp: ''sj-back-sp!''>
    t <= from ifTrue: [self sj: '' (set! ip-sp ''. self sjn: (Lisp at: ''stjit-base'') + d. ^self sj: '')''].
    ^0
  ]
  SysRtJit class >> sjOuter: n [
    <lisp: ''sj-outer!''>
    n = 0 ifTrue: [^self sj: ''c''].
    self sj: ''(load (+ ''.
    self sjOuter: n - 1.
    ^self sj: '' 64))''
  ]
  SysRtJit class >> sjSite: next [
    <lisp: ''sj-site!''>
    | k |
    k := Memory at: (Lisp at: ''stjit-sitex'') + (next * 8).
    k > 0 ifTrue: [^k - 1].
    (Lisp at: ''stjit-sites'') > 255 ifTrue: [^-1].
    Memory at: (Lisp at: ''stjit-site-pcs'') + ((Lisp at: ''stjit-sites'') * 8) put: next.
    Lisp at: ''stjit-sites'' put: (Lisp at: ''stjit-sites'') + 1.
    Memory at: (Lisp at: ''stjit-sitex'') + (next * 8) put: (Lisp at: ''stjit-sites'').
    ^(Lisp at: ''stjit-sites'') - 1
  ]
  SysRtJit class >> sjSend: x argc: argc super: super2 next: next d: d [
    <lisp: ''sj-send!''>
    (argc = 0 and: [(super2 not) and: [(self sjSite: next) >= 0]]) ifTrue: [self sj: '' (let ((v 0) (r (load ''. self sjStk: d - 1. self sj: '')) (ic (+ ib ''. self sjn: 32 * (self sjSite: next). self sj: '')))''. self sj: '' (if (= (load (+ ic 24)) mc-epoch)''. self sj: '' (let ((p (>> (load (+ (load (+ ic 16)) ''. self sjn: 8 * (self mPrim + 3). self sj: '')) 1)))''. self sj: '' (if (and (< p ''. self sjn: self quickSelf. self sj: '') (> p ''. self sjn: self quickSetter. self sj: '')''. self sj: '' (= (& r 7) 0) (= (load ic) (load r)) (= (load (+ ic 8)) ej) (not (or prof-counting step-proc fwd-live)))''. self sj: '' (set! v (load (+ r (* 8 (- ''. self sjn: 3 + self quickGetter. self sj: '' p))))))))''. self sj: '' (if v (begin (store ''. self sjStk: d - 1. self sj: '' v) (set! pc ''. self sjn: next. self sj: '')) (begin''. self sjSendVia: ''stjit-send!'' x: x argc: argc super: super2 next: next d: d. ^self sj: '')))''].
    ^self sjSendVia: ''stjit-send!'' x: x argc: argc super: super2 next: next d: d
  ]
  SysRtJit class >> sjSendVia: fname x: x argc: argc super: super2 next: next d: d [
    <lisp: ''sj-send-via!''>
    self sj: '' (if (''.
    self sj: fname.
    self sj: '' ''.
    self sjn: x.
    self sj: '' ''.
    self sjn: argc.
    self sj: (super2 ifTrue: ['' 1 ''] ifFalse: ['' 0 '']).
    self sjn: next.
    self sj: '' ''.
    self sjn: (Lisp at: ''stjit-base'') + d.
    self sj: '' ''.
    super2 ifTrue: [self sj: ''0''] ifFalse: [(self sjSite: next) < 0 ifTrue: [self sj: ''0''] ifFalse: [self sj: ''(+ ib ''. self sjn: 32 * (self sjSite: next). self sj: '')'']].
    self sj: '' ej) (return 1))''.
    self sjNext: next.
    ^self sjRefresh
  ]
  SysRtJit class >> sjByte: pc [
    <lisp: ''sj-byte''>
    ^Memory u8At: (Lisp at: ''stjit-code'') + pc
  ]
  SysRtJit class >> sjAddr: pc [
    <lisp: ''sj-addr''>
    ^Memory u16At: (Lisp at: ''stjit-code'') + pc
  ]
  SysRtJit class >> sjDepthAt: pc [
    <lisp: ''sj-depth-at''>
    ^Memory at: (Lisp at: ''stjit-depth'') + (pc * 8)
  ]
  SysRtJit class >> sjSetDepth: pc d: d [
    <lisp: ''sj-set-depth!''>
    | old |
    old := Memory at: (Lisp at: ''stjit-depth'') + (pc * 8).
    "(2 : profondeur posée maintenant ; 1 : déjà la même)"
    old < 0 ifTrue: [Memory at: (Lisp at: ''stjit-depth'') + (pc * 8) put: d. ^2].
    old = d ifTrue: [^1].
    ^0
  ]
  SysRtJit class >> sjLead: pc bit: bit [
    <lisp: ''sj-lead!''>
    ^Memory u8At: (Lisp at: ''stjit-lead'') + pc put: ((Memory u8At: (Lisp at: ''stjit-lead'') + pc) bitOr: bit)
  ]
  SysRtJit class >> sjLead: pc [
    <lisp: ''sj-lead''>
    ^Memory u8At: (Lisp at: ''stjit-lead'') + pc
  ]
  SysRtJit class >> sjAnalyze: len [
    <lisp: ''sj-analyze!''>
    "(#439 : passes répétées jusqu''à un point fixe, comme le vérificateur : du code atteint seulement par un
     saut arrière, vu avant ce saut, n''a sa profondeur qu''à la passe suivante)"
    | pc d ok op n y t again r |
    ok := 1.
    op := 0.
    n := 0.
    again := 1.
    self sjLead: 0 bit: 1.
    [ok and: [again]] whileTrue: [again := 0. pc := 0. d := 0. [ok and: [pc < len]] whileTrue: [op := self sjByte: pc. (op >= self opCount or: [(op = self opIrqReturn) or: [op = self opDiscardReturn]]) ifTrue: [ok := 0] ifFalse: [n := pc + (Lisp call: ''op-length'' with: op). n > len ifTrue: [ok := 0]. (ok and: [d >= 0]) ifTrue: [ok := (self sjSetDepth: pc d: d) ~= 0]. d := self sjDepthAt: pc. (ok and: [d >= 0]) ifTrue: [y := (Lisp call: ''op-kind'' with: op) = self kPair ifTrue: [self sjByte: pc + 2] ifFalse: [0]. d := d + (Lisp call: ''op-delta'' with: op with: y). (d < 0 or: [d > 250]) ifTrue: [ok := 0]. (op = self opJump or: [(op = self opJumpFalse) or: [op = self opJumpTrue]]) ifTrue: [t := self sjAddr: pc + 1. t >= len ifTrue: [ok := 0] ifFalse: [r := self sjSetDepth: t d: d. r = 0 ifTrue: [ok := 0]. (r = 2 and: [t <= pc]) ifTrue: [again := 1]. self sjLead: t bit: 1. n < len ifTrue: [self sjLead: n bit: 1]. op = self opJump ifTrue: [d := -1]]] ifFalse: [(op = self opReturnTop or: [(op = self opReturnSelf) or: [op = self opBlockReturn]]) ifTrue: [n < len ifTrue: [self sjLead: n bit: 1]. d := -1] ifFalse: [(op = self opSend or: [(op = self opSuperSend) or: [(op = self opSendArith) or: [(op = self opSendSpecial) or: [op = self opReturnHome]]]]) ifTrue: [n < len ifTrue: [self sjLead: n bit: 2]] ifFalse: [op = self opIntArith ifTrue: [(n < len and: [(self sjByte: n) = self opJumpFalse or: [(self sjByte: n) = self opJumpTrue]]) ifTrue: [self sjLead: n bit: 2]]]]]]. pc := n]]].
    ^ok
  ]
  SysRtJit class >> stjitMaxStraight [ <constant> ^400 ]
  SysRtJit class >> sjHasLoop: len [
    <lisp: ''sj-has-loop?''>
    "(un saut vers un pc qui n''est pas plus loin : boucle en ligne, whileTrue:, to:do:)"
    | pc op n |
    pc := 0.
    [pc < len] whileTrue: [op := self sjByte: pc. n := pc + (Lisp call: ''op-length'' with: op). ((op = self opJump or: [(op = self opJumpFalse) or: [op = self opJumpTrue]]) and: [(self sjAddr: pc + 1) <= pc]) ifTrue: [^1]. pc := n].
    ^0
  ]
  SysRtJit class >> isSjSimple: i [
    <lisp: ''sj-simple?''>
    | k |
    k := self sjKind: i.
    ^k = (Lisp at: ''sk-int'') or: [(k = (Lisp at: ''sk-self'')) or: [k = (Lisp at: ''sk-temp'') and: [self isSjTcached: (Memory at: (Lisp at: ''stjit-arg'') + (i * 8))]]]
  ]
  SysRtJit class >> sjAbLet: d extra: extra [
    <lisp: ''sj-ab-let!''>
    Lisp at: ''stjit-ai'' put: ((self isSjSimple: d - 2) ifTrue: [d - 2] ifFalse: [-1]).
    Lisp at: ''stjit-bi'' put: (((self isSjSimple: d - 1) or: [(self sjKind: d - 1) = (Lisp at: ''sk-reg'')]) ifTrue: [d - 1] ifFalse: [-1]).
    ((Lisp at: ''stjit-ai'') >= 0 and: [((Lisp at: ''stjit-bi'') >= 0) and: [extra = 0]]) ifTrue: [^self sj: '' (begin''].
    self sj: '' (let (''.
    (Lisp at: ''stjit-ai'') < 0 ifTrue: [self sj: ''(a ''. self sjVal: d - 2. self sj: '')''].
    (Lisp at: ''stjit-bi'') < 0 ifTrue: [self sj: '' (b ''. self sjVal: d - 1. self sj: '')''].
    extra ifTrue: [self sj: extra].
    ^self sj: '')''
  ]
  SysRtJit class >> sjA [
    <lisp: ''sj-A!''>
    (Lisp at: ''stjit-ai'') < 0 ifTrue: [^self sj: ''a''].
    ^self sjVal: (Lisp at: ''stjit-ai'')
  ]
  SysRtJit class >> sjB [
    <lisp: ''sj-B!''>
    (Lisp at: ''stjit-bi'') < 0 ifTrue: [^self sj: ''b''].
    ^self sjVal: (Lisp at: ''stjit-bi'')
  ]
  SysRtJit class >> sjB1 [
    <lisp: ''sj-B-1!''>
    ((Lisp at: ''stjit-bi'') >= 0 and: [(self sjKind: (Lisp at: ''stjit-bi'')) = (Lisp at: ''sk-int'')]) ifTrue: [^self sjn: (Memory at: (Lisp at: ''stjit-arg'') + ((Lisp at: ''stjit-bi'') * 8)) - 1].
    self sj: ''(- ''.
    self sjB.
    ^self sj: '' 1)''
  ]
  SysRtJit class >> sjArith: k [
    <lisp: ''sj-arith!''>
    k = 0 ifTrue: [self sj: ''(+? ''. self sjA. self sj: '' ''. self sjB1. ^self sj: '' 0)''].
    k = 1 ifTrue: [self sj: ''(-? ''. self sjA. self sj: '' ''. self sjB1. ^self sj: '' 0)''].
    k = 8 ifTrue: [self sj: ''(let ((t (*? (>> ''. self sjA. self sj: '' 1) ''. self sjB1. ^self sj: '' 1))) (if (= t 1) 0 (| t 1)))''].
    self sj: ''(if ''.
    self sjCond: k.
    ^self sj: '' st-true st-false)''
  ]
  SysRtJit class >> sjCmp: op [
    <lisp: ''sj-cmp!''>
    self sj: ''(''.
    self sj: op.
    self sj: '' ''.
    self sjA.
    self sj: '' ''.
    self sjB.
    ^self sj: '')''
  ]
  SysRtJit class >> sjCond: k [
    <lisp: ''sj-cond!''>
    k = 2 ifTrue: [^self sjCmp: ''<''].
    k = 3 ifTrue: [^self sjCmp: ''>''].
    k = 4 ifTrue: [^self sjCmp: ''<=''].
    k = 5 ifTrue: [^self sjCmp: ''>=''].
    k = 6 ifTrue: [^self sjCmp: ''=''].
    k = 9 ifTrue: [self sj: ''(or ''. self sjCmp: ''=''. self sj: '' (and fwd-live (fwd-same? ''. self sjA. self sj: '' ''. self sjB. ^self sj: '')))''].
    ^self sjCmp: ''!=''
  ]
  SysRtJit class >> isSjCompare: k [
    <lisp: ''sj-compare?''>
    ^k >= 2 and: [(k <= 9) and: [k ~= 8]]
  ]
  SysRtJit class >> sjInts: k d: d [
    <lisp: ''sj-ints!''>
    k = 9 ifTrue: [^self sj: ''1''].
    (self sjKind: d - 1) = (Lisp at: ''sk-int'') ifTrue: [self sj: ''(& ''. self sjA. ^self sj: '' 1)''].
    (self sjKind: d - 2) = (Lisp at: ''sk-int'') ifTrue: [self sj: ''(& ''. self sjB. ^self sj: '' 1)''].
    self sj: ''(& (& ''.
    self sjA.
    self sj: '' ''.
    self sjB.
    ^self sj: '') 1)''
  ]
  SysRtJit class >> sjSpillAb: d [
    <lisp: ''sj-spill-ab!''>
    (self sjKind: d - 2) ~= (Lisp at: ''sk-mem'') ifTrue: [self sj: '' (store ''. self sjStk: d - 2. self sj: '' ''. self sjA. self sj: '')''].
    (self sjKind: d - 1) ~= (Lisp at: ''sk-mem'') ifTrue: [self sj: '' (store ''. self sjStk: d - 1. self sj: '' ''. self sjB. ^self sj: '')''].
    ^0
  ]
  SysRtJit class >> sjSpecialPrim: sel [
    <lisp: ''sj-special-prim''>
    <arg: #sel type: ''Oop''>
    ((Lisp call: ''st-str='' with: sel with: ''at:'') or: [Lisp call: ''st-str='' with: sel with: ''basicAt:'']) ifTrue: [^23].
    ((Lisp call: ''st-str='' with: sel with: ''at:put:'') or: [Lisp call: ''st-str='' with: sel with: ''basicAt:put:'']) ifTrue: [^24].
    ((Lisp call: ''st-str='' with: sel with: ''size'') or: [Lisp call: ''st-str='' with: sel with: ''basicSize'']) ifTrue: [^22].
    (Lisp call: ''st-str='' with: sel with: ''class'') ifTrue: [^21].
    (Lisp call: ''st-str='' with: sel with: ''\\'') ifTrue: [^5].
    (Lisp call: ''st-str='' with: sel with: ''//'') ifTrue: [^4].
    (Lisp call: ''st-str='' with: sel with: ''bitAnd:'') ifTrue: [^12].
    (Lisp call: ''st-str='' with: sel with: ''bitOr:'') ifTrue: [^13].
    (Lisp call: ''st-str='' with: sel with: ''bitXor:'') ifTrue: [^14].
    (Lisp call: ''st-str='' with: sel with: ''bitShift:'') ifTrue: [^15].
    ^0
  ]
  SysRtJit class >> sjFixed [
    <lisp: ''sj-fixed!''>
    self sj: ''(>> (load (+ k ''.
    self sjn: 8 * (self clsFixed + 3).
    ^self sj: '')) 1)''
  ]
  SysRtJit class >> sjSpecialValue: p [
    <lisp: ''sj-special-value!''>
    p = 21 ifTrue: [^self sj: ''k''].
    p = 22 ifTrue: [self sj: ''(let ((m (load (+ r 16)))) (| (<< (- (>> m 8) (if (= (& m 3) 1) 0 ''. self sjFixed. ^self sj: '')) 1) 1))''].
    p = 23 ifTrue: [self sj: ''(if (or (not (& a 1)) (< a 3)) 0 (let ((m (load (+ r 16))) (n (>> a 1)))''. self sj: '' (cond ((= (& m 3) 0) (let ((f ''. self sjFixed. self sj: '')) (if (<= n (- (>> m 8) f)) (load (+ r (<< (+ n f 2) 3))) 0)))''. ^self sj: '' ((= (& m 3) 1) (if (<= n (>> m 8)) (| (<< (load u8 (+ r (+ 23 n))) 1) 1) 0)) (else 0))))''].
    p = 24 ifTrue: [self sj: ''(if (or (not (& a 1)) (< a 3)) 0 (let ((m (load (+ r 16))) (n (>> a 1)))''. self sj: '' (if (or (& m 3) (& m ''. self sjn: (self metaWatched bitOr: self metaFrozen). self sj: '')) 0 (let ((f ''. self sjFixed. ^self sj: '')) (if (<= n (- (>> m 8) f)) (let ((q (+ r (<< (+ n f 2) 3)))) (store q b) (wb-at! r q b) b) 0)))))''].
    p = 12 ifTrue: [^self sj: ''(& r a)''].
    p = 13 ifTrue: [^self sj: ''(| r a)''].
    p = 14 ifTrue: [^self sj: ''(| (^ r a) 1)''].
    self sj: ''(prim-int ''.
    self sjn: p.
    ^self sj: '' (>> r 1) (>> a 1))''
  ]
  SysRtJit class >> sjSpecial: x argc: argc next: next d: d [
    <lisp: ''sj-special!''>
    | p base i |
    p := self sjSpecialPrim: (self oopAt: (Lisp at: ''stjit-lits'') i: x).
    base := d - (argc + 1).
    i := 0.
    (p = 0 or: [argc > 2]) ifTrue: [self sjFlush: d. ^self sjSendVia: ''stjit-special!'' x: x argc: argc super: 0 next: next d: d].
    self sjFlush: base.
    self sj: '' (let ((r ''.
    self sjVal: base.
    self sj: '')''.
    argc > 0 ifTrue: [self sj: '' (a ''. self sjVal: base + 1. self sj: '')''].
    argc > 1 ifTrue: [self sj: '' (b ''. self sjVal: base + 2. self sj: '')''].
    self sj: '' (v 0))''.
    self sj: '' (if ''.
    p >= 22 ifTrue: [self sj: ''(= (& r 3) 0)''] ifFalse: [p = 21 ifTrue: [self sj: ''1''] ifFalse: [self sj: ''(& (& r a) 1)'']].
    self sj: '' (let ((k ''.
    p >= 22 ifTrue: [self sj: ''(load r)''] ifFalse: [p = 21 ifTrue: [self sj: ''(if (& r 3) (if (& r 1) cls-smallint cls-smallfloat) (load r))''] ifFalse: [self sj: ''cls-smallint'']].
    self sj: '')''.
    (self sjSite: next) >= 0 ifTrue: [self sj: '' (ic (+ ib ''. self sjn: 32 * (self sjSite: next). self sj: '')))''. self sj: '' (if (and (= (load ic) k) (= (load (+ ic 16)) ''. self sjn: p. self sj: '') (= (load (+ ic 24)) mc-epoch) (= (load (+ ic 8)) ej)) (set! v ''. self sjSpecialValue: p. self sj: ''))))''] ifFalse: [self sj: '' (s1 ''. self sjLit: x. self sj: '')) (if (not (or prof-counting step-proc fwd-live)) (let ((e (+ sp-cache (<< (& (>> (^ k s1) 4) ''. self sjn: self spCacheSize - 1. self sj: '') 6)))) (if (or (!= (load e) k) (!= (load (+ e 8)) s1)) (set! e (+ e 32)))''. self sj: '' (if (and (= (load e) k) (= (load (+ e 8)) s1) (= (load (+ e 24)) mc-epoch) (= (load (+ e 16)) ''. self sjn: p. self sj: '')) (set! v ''. self sjSpecialValue: p. self sj: ''))))))''].
    i := 0.
    [i <= argc] whileTrue: [(self sjKind: base + i) ~= (Lisp at: ''sk-mem'') ifTrue: [self sj: '' (store ''. self sjStk: base + i. self sj: (i = 0 ifTrue: ['' r)''] ifFalse: [i = 1 ifTrue: ['' a)''] ifFalse: ['' b)'']])]. i := i + 1].
    self sj: '' (if v (begin (store ''.
    self sjStk: base.
    self sj: '' v) (set! pc ''.
    self sjn: next.
    self sj: '')) (begin''.
    self sjSendVia: ''stjit-special!'' x: x argc: argc super: 0 next: next d: d.
    self sj: '')))''.
    ^self sjSet: base k: (Lisp at: ''sk-mem'') x: 0
  ]
  SysRtJit class >> sjOp: pc op: op d: d next: next e: e [
    <lisp: ''sj-op!''>
    | x y v jop int t f |
    x := (Lisp call: ''op-kind'' with: op) >= self kByte ifTrue: [self sjByte: pc + 1] ifFalse: [0].
    y := (Lisp call: ''op-kind'' with: op) = self kPair ifTrue: [self sjByte: pc + 2] ifFalse: [0].
    op = self opPushSelf ifTrue: [self sjSet: d k: (Lisp at: ''sk-self'') x: 0. ^0].
    op = self opPushNil ifTrue: [self sjSet: d k: (Lisp at: ''sk-nil'') x: 0. ^0].
    op = self opPushTrue ifTrue: [self sjSet: d k: (Lisp at: ''sk-true'') x: 0. ^0].
    op = self opPushFalse ifTrue: [self sjSet: d k: (Lisp at: ''sk-false'') x: 0. ^0].
    op = self opPushLit ifTrue: [v := self oopAt: (Lisp at: ''stjit-lits'') i: x. (self isInt: v) ifTrue: [self sjSet: d k: (Lisp at: ''sk-int'') x: (v as: ''Word'')] ifFalse: [self sjSet: d k: (Lisp at: ''sk-lit'') x: x]. ^0].
    op = self opPushTemp ifTrue: [self sjSet: d k: (Lisp at: ''sk-temp'') x: x. ^0].
    op = self opPushIvar ifTrue: [self sjSet: d k: (Lisp at: ''sk-ivar'') x: x. ^0].
    op = self opPushGlobal ifTrue: [self sjSet: d k: (Lisp at: ''sk-global'') x: x. ^0].
    op = self opPushOuter ifTrue: [self sj: '' (store ''. self sjStk: d. self sj: '' (load (+ ''. self sjOuter: x. self sj: '' ''. self sjn: 8 * ((3 + self cFixed) + y). self sj: '')))''. self sjSet: d k: (Lisp at: ''sk-mem'') x: 0. ^0].
    op = self opStoreTemp ifTrue: [self sjFlush: d - 1. (self isSjTcached: x) ifTrue: [self sj: '' (set! tv''. self sjn: x. self sj: '' ''. self sjVal: d - 1. self sj: '') (store ''. self sjTemp: x. self sj: '' tv''. self sjn: x. self sj: '')''] ifFalse: [self sj: '' (store ''. self sjTemp: x. self sj: '' ''. self sjVal: d - 1. self sj: '')'']. ^0].
    op = self opStoreIvar ifTrue: [self sjFlush: d - 1. self sj: '' (if (& (load (+ s 16)) ''. self sjn: self metaFrozen. self sj: '') (begin (store ''. self sjStk: d - 1. self sj: '' ''. self sjVal: d - 1. self sj: '')''. self sjSync: next d: d. self sj: '' (attempt-to-assign! s ''. self sjn: x + 1. self sj: '') (return 1))) (if (& (load (+ s 16)) ''. self sjn: self metaWatched. self sj: '') (begin (set! ip-pc pc) (barrier-hit! s))) (let ((v ''. self sjVal: d - 1. self sj: '')) (store (+ s ''. self sjn: 8 * (x + 3). self sj: '') v) (wb-at! s (+ s ''. self sjn: 8 * (x + 3). self sj: '') v))''. ^0].
    op = self opStoreGlobal ifTrue: [self sjFlush: d - 1. self sj: '' (let ((v ''. self sjVal: d - 1. self sj: '') (a ''. self sjLit: x. self sj: '')) (if (& (load (+ a 16)) ''. self sjn: self metaFrozen. self sj: '') (begin (store ''. self sjStk: d - 1. self sj: '' v)''. self sjSync: next d: d. self sj: '' (attempt-to-assign! a 2) (return 1))) (store (+ a 32) v) (wb-at! a (+ a 32) v))''. ^0].
    op = self opStoreOuter ifTrue: [self sjFlush: d - 1. self sj: '' (let ((sjo ''. self sjOuter: x. self sj: '')) (store (+ sjo ''. self sjn: 8 * ((3 + self cFixed) + y). self sj: '') ''. self sjVal: d - 1. self sj: '') (ctx-touch! sjo))''. ^0].
    op = self opPop ifTrue: [^0].
    op = self opDup ifTrue: [(self sjKind: d - 1) = (Lisp at: ''sk-mem'') ifTrue: [self sj: '' (store ''. self sjStk: d. self sj: '' ''. self sjVal: d - 1. self sj: '')''. self sjSet: d k: (Lisp at: ''sk-mem'') x: 0] ifFalse: [self sjSet: d k: (self sjKind: d - 1) x: (Memory at: (Lisp at: ''stjit-arg'') + ((d - 1) * 8))]. ^0].
    (op = self opSend or: [op = self opSuperSend]) ifTrue: [self sjFlush: d. self sjSend: x argc: y super: op = self opSuperSend next: next d: d. ^0].
    op = self opSendSpecial ifTrue: [self sjSpecial: x argc: y next: next d: d. ^0].
    (op = self opSendArith or: [op = self opIntArith]) ifTrue: [jop := next < e ifTrue: [self sjByte: next] ifFalse: [0]. int := op = self opIntArith. self sjFlush: d - 2. self sjAbLet: d extra: 0. ((self isSjCompare: y) and: [(jop = self opJumpFalse or: [jop = self opJumpTrue]) and: [(Lisp at: ''stjit-structured'') not]]) ifTrue: [t := self sjAddr: next + 1. f := next + 3. self sj: '' (if ''. self sjInts: y d: d. self sj: '' (begin (if ''. self sjCond: y. self sj: '' (set! pc ''. self sjn: (jop = self opJumpTrue ifTrue: [t] ifFalse: [f]). self sj: '') (set! pc ''. self sjn: (jop = self opJumpTrue ifTrue: [f] ifFalse: [t]). self sj: ''))''. self sjBackSp: next t: t d: d - 2. self sj: '') (begin''. self sjSpillAb: d. int ifTrue: [self sjIntSlow: x next: next d: d] ifFalse: [self sjSend: x argc: 1 super: 0 next: next d: d]. self sj: '')))''. self sjSet: d - 2 k: (Lisp at: ''sk-mem'') x: 0. ^0]. ((Lisp at: ''stjit-structured'') and: [((d - 2) < (Lisp at: ''stjit-nregs'')) and: [int not]]) ifTrue: [self sj: '' (set! y''. self sjn: d - 2. self sj: '' (if ''. self sjInts: y d: d. self sj: '' ''. self sjArith: y. self sj: '' 0))''. self sj: '' (if (not y''. self sjn: d - 2. self sj: '') (begin''. self sjSpillAb: d. self sjSend: x argc: 1 super: 0 next: next d: d. self sj: '' (set! y''. self sjn: d - 2. self sj: '' (load ''. self sjStk: d - 2. self sj: ''))''. self sj: '')))''. self sjSet: d - 2 k: (Lisp at: ''sk-reg'') x: 0. ^0]. self sj: '' (let ((r 0)) (if ''. self sjInts: y d: d. self sj: '' (set! r ''. self sjArith: y. self sj: ''))''. self sj: '' (if r (begin (store ''. self sjStk: d - 2. self sj: '' r) (set! pc ''. self sjn: next. self sj: '')) (begin''. self sjSpillAb: d. int ifTrue: [self sjIntSlow: x next: next d: d] ifFalse: [self sjSend: x argc: 1 super: 0 next: next d: d]. self sj: ''))))''. self sjSet: d - 2 k: (Lisp at: ''sk-mem'') x: 0. ^0].
    (op = self opReturnTop or: [op = self opBlockReturn]) ifTrue: [self sj: '' (let ((v ''. self sjVal: d - 1. self sj: ''))''. self sjSync: next d: d - 1. self sj: '' (finish-return! v) (return 1))''. ^1].
    op = self opReturnSelf ifTrue: [self sjSync: next d: d. self sj: '' (finish-return! s) (return 1)''. ^1].
    op = self opReturnHome ifTrue: [self sjFlush: d. self sjSync: next d: d. self sj: '' (op-h-return-home) (return 1)''. ^1].
    op = self opJump ifTrue: [self sjFlush: d. self sjGoto: (self sjAddr: pc + 1) _d: d. self sjBackSp: pc t: (self sjAddr: pc + 1) d: d. ^1].
    (op = self opJumpFalse or: [op = self opJumpTrue]) ifTrue: [self sjFlush: d - 1. self sj: '' (let ((v ''. self sjVal: d - 1. self sj: '')) (cond ((= v ''. self sj: (op = self opJumpFalse ifTrue: [''st-false''] ifFalse: [''st-true'']). self sj: '') (set! pc ''. self sjn: (self sjAddr: pc + 1). self sj: '')) ((= v ''. self sj: (op = self opJumpFalse ifTrue: [''st-true''] ifFalse: [''st-false'']). self sj: '') (set! pc ''. self sjn: next. self sj: '')) (else (stjit-nonbool! ''. self sjn: pc. self sj: '' v ''. self sjn: (Lisp at: ''stjit-base'') + (d - 1). self sj: '') (return 1)))''. self sjBackSp: pc t: (self sjAddr: pc + 1) d: d - 1. self sj: '')''. ^1].
    op = self opPushBlock ifTrue: [self sjFlush: d. self sjSync: next d: d. self sj: '' (gc-check!)''. self sjRefresh. self sj: '' (store (+ c 16) (| (load (+ c 16)) ''. self sjn: self metaEscaped. self sj: ''))''. self sj: '' (let ((k (oop-alloc cls-block ''. self sjn: self fmtPtr. self sj: '' 4))) (store (+ k 24) c) (store (+ k 32) ''. self sjLit: x. self sj: '') (store (+ k 40) s) (store ''. self sjStk: d. self sj: '' k))''. self sjSet: d k: (Lisp at: ''sk-mem'') x: 0. ^0].
    op = self opTestClass ifTrue: [self sj: '' (store ''. self sjStk: d. self sj: '' (if (= (oop-class ''. self sjVal: d - 1. self sj: '') ''. self sjLit: x. self sj: '') st-true st-false))''. self sjSet: d k: (Lisp at: ''sk-mem'') x: 0. ^0].
    op = self opPushIvarOf ifTrue: [self sj: '' (store ''. self sjStk: d. self sj: '' (let ((o (load ''. self sjTemp: x. self sj: ''))) (if (and (= (& o 7) 0) (= (& (load (+ o 16)) 3) 0) (< ''. self sjn: y. self sj: '' (>> (load (+ o 16)) 8))) (load (+ o ''. self sjn: 24 + (8 * y). self sj: '')) (begin (set! ip-pc pc) (opt-ivar-at o ''. self sjn: y. self sj: '')))))''. self sjSet: d k: (Lisp at: ''sk-mem'') x: 0. ^0].
    op = self opStoreIvarOf ifTrue: [self sjFlush: d - 1. self sj: '' (set! ip-pc pc) (opt-ivar-at-put! (load ''. self sjTemp: x. self sj: '') ''. self sjn: y. self sj: '' ''. self sjVal: d - 1. self sj: '')''. ^0].
    op = self opPushContext ifTrue: [self sj: '' (ctx-escape-chain! c) (store ''. self sjStk: d. self sj: '' c)''. self sjSet: d k: (Lisp at: ''sk-mem'') x: 0. ^0].
    self sj: '' (return 1)''.
    ^1
  ]
  SysRtJit class >> sjBlock: s e: e [
    <lisp: ''sj-block!''>
    | pc ended op n resumes last |
    pc := s.
    ended := 0.
    op := 0.
    n := 0.
    resumes := 0.
    last := s.
    self sj: ''(if (or (= pc ''.
    self sjn: s.
    self sj: '')''.
    pc := s + 1.
    [pc < e] whileTrue: [(self sjLead: pc) = 2 ifTrue: [self sj: '' (= pc ''. self sjn: pc. self sj: '')''. resumes := 1]. pc := pc + 1].
    self sj: '') (begin (set! q 1)''.
    resumes ifTrue: [self sj: '' (if (= pc ''. self sjn: s. self sj: '') (begin''] ifFalse: [self sj: '' (if 1 (begin''].
    self sjResetStack: (self sjDepthAt: s).
    pc := s.
    [pc < e] whileTrue: [op := self sjByte: pc. n := pc + (Lisp call: ''op-length'' with: op). (pc > s and: [(self sjLead: pc) = 2]) ifTrue: [self sj: '')) (if (= pc ''. self sjn: pc. self sj: '') (begin''. self sjResetStack: (self sjDepthAt: pc)]. ended := self sjOp: pc op: op d: (self sjDepthAt: pc) next: n e: e. last := pc. pc := n].
    ended not ifTrue: [self sjFlush: (self sjDepthAt: e). self sjGoto: e _d: (self sjDepthAt: e)].
    self sj: '')) (if prof-on (begin (set! ip-pc pc) (set! ip-sp ''.
    self sjn: (Lisp at: ''stjit-base'') + (self sjExitDepth: last e: e ended: ended).
    self sj: '') (sti) (cli) (if (!= ip-ctx c0) (return 1))''.
    self sjRefresh.
    ^self sj: ''))))
''
  ]
  SysRtJit class >> sjBlocks: len [
    <lisp: ''sj-blocks!''>
    | pc s nb i |
    pc := 0.
    s := 0.
    nb := 0.
    i := 0.
    [i <= len] whileTrue: [Memory at: (Lisp at: ''stjit-bidx'') + (i * 8) put: 0. i := i + 1].
    [pc < len] whileTrue: [s := pc. pc := pc + (Lisp call: ''op-length'' with: (self sjByte: pc)). [pc < len and: [((Memory u8At: (Lisp at: ''stjit-lead'') + pc) ~= 1) and: [(Memory u8At: (Lisp at: ''stjit-lead'') + pc) ~= 3]]] whileTrue: [pc := pc + (Lisp call: ''op-length'' with: (self sjByte: pc))]. (self sjDepthAt: s) >= 0 ifTrue: [Memory at: (Lisp at: ''stjit-bs'') + (nb * 8) put: s. Memory at: (Lisp at: ''stjit-be'') + (nb * 8) put: pc. Memory at: (Lisp at: ''stjit-bidx'') + (s * 8) put: nb + 1. nb := nb + 1]].
    ^nb
  ]
  SysRtJit class >> sjRegions: nb [
    <lisp: ''sj-regions!''>
    | i nr pc last e op t j k ok a b |
    i := 0.
    nr := 0.
    [i < nb] whileTrue: [Memory at: (Lisp at: ''stjit-rb'') + (i * 8) put: 0. pc := Memory at: (Lisp at: ''stjit-bs'') + (i * 8). last := 0. e := Memory at: (Lisp at: ''stjit-be'') + (i * 8). [pc < e] whileTrue: [last := pc. pc := pc + (Lisp call: ''op-length'' with: (self sjByte: pc))]. op := self sjByte: last. (op = self opJump or: [(op = self opJumpFalse) or: [op = self opJumpTrue]]) ifTrue: [t := self sjAddr: last + 1. (t <= last and: [(Memory at: (Lisp at: ''stjit-bidx'') + (t * 8)) > 0]) ifTrue: [j := (Memory at: (Lisp at: ''stjit-bidx'') + (t * 8)) - 1. k := 0. ok := 1. [ok and: [k < nr]] whileTrue: [a := Memory at: (Lisp at: ''stjit-rs'') + (k * 8). b := Memory at: (Lisp at: ''stjit-re'') + (k * 8). (i < a or: [(j > b) or: [(a <= j and: [i <= b]) or: [j <= a and: [b <= i]]]]) not ifTrue: [ok := 0]. k := k + 1]. ok ifTrue: [Memory at: (Lisp at: ''stjit-rs'') + (nr * 8) put: j. Memory at: (Lisp at: ''stjit-re'') + (nr * 8) put: i. Memory at: (Lisp at: ''stjit-rb'') + (i * 8) put: nr + 1. nr := nr + 1]]]. i := i + 1].
    Lisp at: ''stjit-nregions'' put: nr
  ]
  SysRtJit class >> sjSbail [
    <lisp: ''sj-sbail!''>
    Lisp at: ''stjit-sfail'' put: 1
  ]
  SysRtJit class >> sjRegionAt: pc [
    <lisp: ''sj-region-at''>
    | k r |
    k := 0.
    r := -1.
    [k < (Lisp at: ''stjit-nregions'')] whileTrue: [(Memory at: (Lisp at: ''stjit-rh'') + (k * 8)) = pc ifTrue: [r := k]. k := k + 1].
    ^r
  ]
  SysRtJit class >> sjSjoin: d [
    <lisp: ''sj-sjoin!''>
    self sjFlush: d.
    ^self sjResetStack: d
  ]
  SysRtJit class >> sjSwindow: h dh: dh [
    <lisp: ''sj-swindow!''>
    self sj: '' (if (irq-wanted) (begin (set! ip-pc ''.
    self sjn: h.
    self sj: '') (set! ip-sp ''.
    self sjn: (Lisp at: ''stjit-base'') + dh.
    ^self sj: '') (sti) (cli) (if (or (!= ip-ctx c0) (!= gc-moves g)) (return 1))))''
  ]
  SysRtJit class >> sjScond: a op: op d: d [
    <lisp: ''sj-scond!''>
    | fm |
    self sjFlush: d - 1.
    (Lisp at: ''stjit-fusedv'') ifTrue: [fm := (Lisp at: ''stjit-fusedv''). Lisp at: ''stjit-fusedv'' put: 0. self sj: (op = self opJumpFalse ifTrue: ['' (if (not v) (begin''] ifFalse: ['' (if v (begin'']). ^fm].
    self sj: '' (let ((v ''.
    self sjVal: d - 1.
    self sj: ''))''.
    self sj: '' (if (= v ''.
    self sj: (op = self opJumpFalse ifTrue: [''st-false''] ifFalse: [''st-true'']).
    self sj: '') (begin''.
    ^0
  ]
  SysRtJit class >> sjSthen: op fm: fm [
    <lisp: ''sj-sthen!''>
    fm ifTrue: [^self sj: '') (begin''].
    self sj: '') (if (= v ''.
    self sj: (op = self opJumpFalse ifTrue: [''st-true''] ifFalse: [''st-false'']).
    ^self sj: '') (begin''
  ]
  SysRtJit class >> sjScondEnd: a d: d fm: fm [
    <lisp: ''sj-scond-end!''>
    fm ifTrue: [^self sj: (fm = 2 ifTrue: [''))))''] ifFalse: ['')))''])].
    self sj: '') (begin (stjit-nonbool! ''.
    self sjn: a.
    self sj: '' v ''.
    self sjn: (Lisp at: ''stjit-base'') + (d - 1).
    ^self sj: '') (return 1)))))''
  ]
  SysRtJit class >> sjSfuse: pc op: op d: d n: n [
    <lisp: ''sj-sfuse!''>
    | x y |
    x := self sjByte: pc + 1.
    y := self sjByte: pc + 2.
    self sjFlush: d - 2.
    self sjAbLet: d extra: 0.
    self sj: '' (let ((v (if ''.
    self sjInts: y d: d.
    self sj: '' ''.
    self sjCond: y.
    self sj: '' (begin''.
    self sjSpillAb: d.
    op = self opIntArith ifTrue: [self sjIntSlow: x next: n d: d. self sj: '' 0''] ifFalse: [self sjSend: x argc: 1 super: 0 next: n d: d. self sj: '' (let ((u (load ''. self sjStk: d - 2. self sj: ''))) (if (= u st-true) 1 (if (= u st-false) 0''. self sj: '' (begin (stjit-nonbool! ''. self sjn: n. self sj: '' u ''. self sjn: (Lisp at: ''stjit-base'') + (d - 2). self sj: '') (return 1) 0))))''].
    self sj: ''))))''.
    self sjSet: d - 2 k: (Lisp at: ''sk-mem'') x: 0.
    Lisp at: ''stjit-fusedv'' put: 2
  ]
  SysRtJit class >> sjSexit: k t: t [
    <lisp: ''sj-sexit!''>
    self sj: '' (set! w''.
    self sjn: k.
    self sj: '' 0)''.
    k = 0 ifTrue: [self sj: '' (set! pc ''. self sjn: t. ^self sj: '')''].
    ^0
  ]
  SysRtJit class >> sjSseq: p q: q k: k h: h e: e [
    <lisp: ''sj-sseq!''>
    | pc op n d done fm r t j f t2 |
    pc := p.
    op := 0.
    n := 0.
    d := 0.
    done := 0.
    fm := 0.
    [done not and: [((Lisp at: ''stjit-sfail'') not) and: [pc < q]]] whileTrue: [op := self sjByte: pc. n := pc + (Lisp call: ''op-length'' with: op). d := self sjDepthAt: pc. d < 0 ifTrue: [self sjSbail] ifFalse: [(pc ~= h and: [(self sjRegionAt: pc) >= 0]) ifTrue: [r := self sjRegionAt: pc. (Memory at: (Lisp at: ''stjit-rend'') + (r * 8)) > q ifTrue: [self sjSbail] ifFalse: [pc := self sjSloop: k + 1 h: pc e: (Memory at: (Lisp at: ''stjit-rend'') + (r * 8))]] ifFalse: [(op = self opJumpFalse or: [op = self opJumpTrue]) ifTrue: [t := self sjAddr: pc + 1. (t = h and: [(n = e) and: [q = e]]) ifTrue: [fm := self sjScond: pc op: op d: d. self sjSjoin: d - 1. self sjSwindow: h dh: (self sjDepthAt: h). self sjSthen: op fm: fm. self sjSexit: k t: e. self sjScondEnd: pc d: d fm: fm. done := 1] ifFalse: [t <= pc ifTrue: [self sjSbail] ifFalse: [t >= q ifTrue: [(t = e and: [q = e]) ifTrue: [fm := self sjScond: pc op: op d: d. self sjSjoin: d - 1. self sjSexit: k t: t. self sjSthen: op fm: fm. self sjResetStack: d - 1. self sjSseq: n q: q k: k h: h e: e. self sjScondEnd: pc d: d fm: fm. done := 1] ifFalse: [self sjSbail]] ifFalse: [j := t - 3. f := 0. (j > pc and: [((self sjByte: j) = self opJump) and: [((self sjAddr: j + 1) > t) and: [((self sjAddr: j + 1) <= q) and: [(self sjDepthAt: t) = (d - 1)]]]]) ifTrue: [f := self sjAddr: j + 1]. fm := self sjScond: pc op: op d: d. self sjSjoin: d - 1. f ifTrue: [self sjSseq: t q: f k: k h: h e: e. self sjSjoin: (self sjDepthAt: f). self sjSthen: op fm: fm. self sjResetStack: d - 1. self sjSseq: n q: j k: k h: h e: e. self sjSjoin: (self sjDepthAt: f). self sjScondEnd: pc d: d fm: fm. self sjResetStack: (self sjDepthAt: f). pc := f] ifFalse: [self sjSthen: op fm: fm. self sjResetStack: d - 1. self sjSseq: n q: t k: k h: h e: e. self sjSjoin: (self sjDepthAt: t). self sjScondEnd: pc d: d fm: fm. self sjResetStack: (self sjDepthAt: t). pc := t]]]]] ifFalse: [((op = self opSendArith or: [op = self opIntArith]) and: [(self isSjCompare: (self sjByte: pc + 2)) and: [(n < q) and: [((self sjByte: n) = self opJumpFalse or: [(self sjByte: n) = self opJumpTrue]) and: [(((self sjLead: n) bitAnd: 1) = 0) and: [(self sjDepthAt: n) = (d - 1)]]]]]) ifTrue: [self sjSfuse: pc op: op d: d n: n. pc := n] ifFalse: [op = self opJump ifTrue: [t2 := self sjAddr: pc + 1. (t2 = h and: [(n = e) and: [q = e]]) ifTrue: [self sjSjoin: d. self sjSwindow: h dh: (self sjDepthAt: h). done := 1] ifFalse: [self sjSbail]] ifFalse: [(self sjOp: pc op: op d: d next: n e: q) ifTrue: [n < q ifTrue: [self sjSbail] ifFalse: [done := 1]] ifFalse: [pc := n]]]]]]].
    (done not and: [pc ~= q]) ifTrue: [self sjSbail].
    ^pc
  ]
  SysRtJit class >> sjSloop: k h: h e: e [
    <lisp: ''sj-sloop!''>
    k >= 8 ifTrue: [self sjSbail] ifFalse: [self sjSjoin: (self sjDepthAt: h). self sj: '' (let ((w''. self sjn: k. self sj: '' 1)) (while w''. self sjn: k. self sjSseq: h q: e k: k h: h e: e. self sj: ''))''. self sjResetStack: (self sjDepthAt: e)].
    ^e
  ]
  SysRtJit class >> sjStructured: r [
    <lisp: ''sj-structured!''>
    | h e sites smark |
    h := Memory at: (Lisp at: ''stjit-rh'') + (r * 8).
    e := Memory at: (Lisp at: ''stjit-rend'') + (r * 8).
    smark := Lisp call: ''stjit-asm-mark''.
    sites := (Lisp at: ''stjit-sites'').
    ((e - h) <= (Lisp at: ''stjit-max-structured'') and: [(self sjDepthAt: e) >= 0]) ifTrue: [Lisp at: ''stjit-structured'' put: 1. Lisp at: ''stjit-sfail'' put: 0. self sj: ''
(if (and (= pc ''. self sjn: h. self sj: '') (not prof-on)) (begin (set! q 1)''. self sjResetStack: (self sjDepthAt: h). self sjSloop: 0 h: h e: e. self sj: ''))
''. Lisp at: ''stjit-structured'' put: 0. (Lisp at: ''stjit-sfail'') ifTrue: [Lisp call: ''stjit-asm-rewind'' with: smark. [(Lisp at: ''stjit-sites'') > sites] whileTrue: [Lisp at: ''stjit-sites'' put: (Lisp at: ''stjit-sites'') - 1. Memory at: (Lisp at: ''stjit-sitex'') + ((Memory at: (Lisp at: ''stjit-site-pcs'') + ((Lisp at: ''stjit-sites'') * 8)) * 8) put: 0]. ^0]. ^0].
    ^0
  ]
  SysRtJit class >> sjEmitBlocks: nb [
    <lisp: ''sj-emit-blocks!''>
    | i h done k best k2 k3 |
    i := 0.
    h := 0.
    [h < (Lisp at: ''stjit-nregions'')] whileTrue: [Memory at: (Lisp at: ''stjit-rh'') + (h * 8) put: (Memory at: (Lisp at: ''stjit-bs'') + ((Memory at: (Lisp at: ''stjit-rs'') + (h * 8)) * 8)). Memory at: (Lisp at: ''stjit-rend'') + (h * 8) put: (Memory at: (Lisp at: ''stjit-be'') + ((Memory at: (Lisp at: ''stjit-re'') + (h * 8)) * 8)). h := h + 1].
    [i < nb] whileTrue: [done := 0. [done not] whileTrue: [k := 0. best := -1. [k < (Lisp at: ''stjit-nregions'')] whileTrue: [((Memory at: (Lisp at: ''stjit-rs'') + (k * 8)) = i and: [((Memory at: (Lisp at: ''stjit-re'') + (k * 8)) >= 0) and: [best < 0 or: [(Memory at: (Lisp at: ''stjit-re'') + (k * 8)) > (Memory at: (Lisp at: ''stjit-re'') + (best * 8))]]]) ifTrue: [best := k]. k := k + 1]. best < 0 ifTrue: [done := 1] ifFalse: [self sj: ''(let ((r''. self sjn: best. self sj: '' 1))''. self sjRegionTemps: i i: (Memory at: (Lisp at: ''stjit-re'') + (best * 8)) delta: 1. self sjStructured: best. self sj: '' (while r''. self sjn: best. self sj: '' (set! r''. self sjn: best. self sj: '' 0)
''. Memory at: (Lisp at: ''stjit-rs'') + (best * 8) put: -1 - i]]. self sjBlock: (Memory at: (Lisp at: ''stjit-bs'') + (i * 8)) e: (Memory at: (Lisp at: ''stjit-be'') + (i * 8)). (Memory at: (Lisp at: ''stjit-rb'') + (i * 8)) > 0 ifTrue: [k2 := (Memory at: (Lisp at: ''stjit-rb'') + (i * 8)) - 1. self sj: ''(if (= pc ''. self sjn: (Memory at: (Lisp at: ''stjit-bs'') + ((-1 - (Memory at: (Lisp at: ''stjit-rs'') + (k2 * 8))) * 8)). self sj: '') (begin (if (irq-wanted) (begin (set! ip-pc pc) (sti) (cli) (if (or (!= ip-ctx c0) (!= gc-moves g)) (return 1))))''. self sj: '' (set! r''. self sjn: k2. self sj: '' 1)))
'']. k3 := 0. [k3 < (Lisp at: ''stjit-nregions'')] whileTrue: [(Memory at: (Lisp at: ''stjit-re'') + (k3 * 8)) = i ifTrue: [self sj: ''))
''. self sjRegionTemps: -1 - (Memory at: (Lisp at: ''stjit-rs'') + (k3 * 8)) i: i delta: -1]. k3 := k3 + 1]. i := i + 1]
  ]
  SysRtJit class >> sjExitDepth: last e: e ended: ended [
    <lisp: ''sj-exit-depth''>
    | op |
    op := self sjByte: last.
    ended not ifTrue: [^self sjDepthAt: e].
    op = self opJump ifTrue: [^self sjDepthAt: last].
    (op = self opJumpFalse or: [op = self opJumpTrue]) ifTrue: [^(self sjDepthAt: last) - 1].
    ^0
  ]
  SysRtJit class >> sjResetStack: d [
    <lisp: ''sj-reset-stack!''>
    | i |
    i := 0.
    [i < (d + 1)] whileTrue: [self sjSet: i k: (Lisp at: ''sk-mem'') x: 0. i := i + 1]
  ]
  SysRtJit class >> stjitBuffers: len [
    <lisp: ''stjit-buffers!''>
    | i |
    (len + 1) > (Lisp at: ''stjit-cap'') ifTrue: [Lisp at: ''stjit-cap'' put: 2 * (len + 1). Lisp at: ''stjit-depth'' put: (SysRtBase xmalloc: 8 * (Lisp at: ''stjit-cap'')). Lisp at: ''stjit-lead'' put: (SysRtBase xmalloc: (Lisp at: ''stjit-cap'')). Lisp at: ''stjit-bs'' put: (SysRtBase xmalloc: 8 * (Lisp at: ''stjit-cap'')). Lisp at: ''stjit-be'' put: (SysRtBase xmalloc: 8 * (Lisp at: ''stjit-cap'')). Lisp at: ''stjit-bidx'' put: (SysRtBase xmalloc: 8 * (Lisp at: ''stjit-cap'')). Lisp at: ''stjit-rb'' put: (SysRtBase xmalloc: 8 * (Lisp at: ''stjit-cap'')). Lisp at: ''stjit-rs'' put: (SysRtBase xmalloc: 8 * (Lisp at: ''stjit-cap'')). Lisp at: ''stjit-re'' put: (SysRtBase xmalloc: 8 * (Lisp at: ''stjit-cap'')). Lisp at: ''stjit-sitex'' put: (SysRtBase xmalloc: 8 * (Lisp at: ''stjit-cap'')). Lisp at: ''stjit-rh'' put: (SysRtBase xmalloc: 8 * (Lisp at: ''stjit-cap'')). Lisp at: ''stjit-rend'' put: (SysRtBase xmalloc: 8 * (Lisp at: ''stjit-cap''))].
    (Lisp at: ''stjit-kind'') = 0 ifTrue: [Lisp at: ''stjit-kind'' put: (SysRtBase xmalloc: 256). Lisp at: ''stjit-arg'' put: (SysRtBase xmalloc: 8 * 256). Lisp at: ''stjit-tc'' put: (SysRtBase xmalloc: 256). Lisp at: ''stjit-treads'' put: (SysRtBase xmalloc: 8 * 256). Lisp at: ''stjit-site-pcs'' put: (SysRtBase xmalloc: 8 * 256)].
    i := 0.
    [i <= len] whileTrue: [Memory at: (Lisp at: ''stjit-depth'') + (i * 8) put: -1. Memory at: (Lisp at: ''stjit-sitex'') + (i * 8) put: 0. Memory u8At: (Lisp at: ''stjit-lead'') + i put: 0. i := i + 1]
  ]
  SysRtJit class >> stjitCompile: m [
    <lisp: ''stjit-compile!''>
    <arg: #m type: ''Oop''>
    <indirectSafe>
    "(appel indirect : l''initialisation de l''unité compilée, qui ne fait que poser ses globales et rend
     l''entrée de la traduction ; elle ne collecte pas)"
    | code len e nb x x2 |
    code := self oopAt: m i: self mCode.
    len := 0.
    e := 0.
    nb := 0.
    len := self oopSize: code.
    "(les octets d''une méthode gelée, lus le temps de la compilation, sans point sûr)"
    Lisp at: ''stjit-code'' put: (code as: ''Word'') + 24.
    (len = 0 or: [len > (Lisp at: ''stjit-max-bytes'')]) ifTrue: [^self stjitFail: m].
    self stjitBuffers: len.
    (self sjAnalyze: len) not ifTrue: [^self stjitFail: m].
    "(#427 : une méthode sans boucle de plus de stjitMaxStraight octets reste à l''interpréteur : son code
     natif n''est pas réexécuté assez pour payer la place qu''il prend dans les caches d''instructions)"
    (len > self stjitMaxStraight and: [(self sjHasLoop: len) not]) ifTrue: [
      "(épique #437, étape 2c : confiée à l''optimiseur s''il tourne, une seule fois ; il la traduit par
       l''IR, dont le code tient moins de place)"
      ((Lisp at: ''opt-queue'') ~= 0 and: [(Lisp at: ''opt-sem'') ~= 0]) ifTrue: [Lisp call: ''opt-enqueue!'' with: m].
      ^self stjitFail: m].
    Lisp at: ''stjit-base'' put: self cFixed + ((self methNargs: m) + (self methNtemps: m)).
    Lisp at: ''stjit-lits'' put: (self oopAt: m i: self mLits).
    "flot de jetons, avec son texte pour la mise au point (stjit-dump) et le texte refusé de la voie 3"
    Lisp call: ''stjit-asm-begin'' with: (((Lisp at: ''stjit-emit'') = 3 or: [(Lisp at: ''stjit-dump'') ~= 0]) ifTrue: [2] ifFalse: [1]).
    self sj: ''(define (stjit-f''.
    self sjn: (Lisp at: ''stjit-compiled'').
    Lisp at: ''stjit-sites'' put: 0.
    nb := self sjBlocks: len.
    self sjRegions: nb.
    self sjTlocalInit: len.
    self sj: '')
  (let ((c0 ip-ctx) (p 0) (q 0) (c 0) (l 0) (s 0) (g 0) (pc ip-pc)
        (ej ip-jit)
        (ib (+ stjit-arena (stjit-zone ip-jit)))''.
    (Lisp at: ''stjit-tlocal'') ifTrue: [x := 0. [x < ((Lisp at: ''stjit-base'') - self cFixed)] whileTrue: [self sj: '' (tv''. self sjn: x. self sj: '' 0)''. x := x + 1]].
    (Lisp at: ''stjit-nregions'') > 0 ifTrue: [x2 := 0. [x2 < (Lisp at: ''stjit-nregs'')] whileTrue: [self sj: '' (y''. self sjn: x2. self sj: '' 0)''. x2 := x2 + 1]].
    self sj: '')
    (while 1
     ''.
    self sjRefresh.
    self sj: '' (set! g gc-moves)
      (set! q 0)
''.
    self sjEmitBlocks: nb.
    self sj: ''        (if (not q) (begin (set! ip-pc pc) (return p)))
      (set! p 1)
      (if (irq-wanted) (begin (set! ip-pc pc) (sti) (cli) (if (!= ip-ctx c0) (return 1)))))
    0))
stjit-f''.
    self sjn: (Lisp at: ''stjit-compiled'').
    self sj: ''
''.
    (Lisp at: ''stjit-dump'') ifTrue: [self stjitDump: (Lisp call: ''stjit-asm-text'')].
    "traduction par l''émetteur direct (SysRtAsm) ; un texte qu''il refuse laisse la méthode à
     l''interpréteur. Voie (stjit-emit) 3 : un texte refusé arrête tout (texte écrit, trap 9 ; job jit
     de la CI). La comparaison avec le service de compilation de la VM (op 66) est retirée avec lui
     (épique #299, étape 10i-1)"
    "(hors du temps virtuel, des tranches et des budgets, CLOCK_HIDE : une traduction du service ne
     les entamait pas, l''émetteur direct ne le fait pas davantage ; ses instructions restent comptées)"
    Sys op: 89 p1: 0 l1: 1 p2: 0 l2: 0.
    e := Lisp call: ''stjit-asm-run''.
    Sys op: 89 p1: 0 l1: 0 p2: 0 l2: 0.
    e < 0 ifTrue: [Lisp at: ''stjit-asm-refused'' put: (Lisp at: ''stjit-asm-refused'') + 1].
    (e < 0 and: [(Lisp at: ''stjit-emit'') = 3]) ifTrue: [
      SysRtBase putStr: ''émetteur direct : texte refusé''.
      Sys putChar: 10.
      SysRtBase putStr: (SysRtBase sbStr: (Lisp call: ''stjit-asm-text'')).
      Sys trap: 9].
    e < 0 ifTrue: [^self stjitFail: m].
    (Lisp at: ''stjit-profiling'') ifTrue: [self stjitProfNew: e].
    Lisp at: ''stjit-compiled'' put: (Lisp at: ''stjit-compiled'') + 1.
    (Lisp at: ''stjit-hint'') ifTrue: [Sys op: 71 p1: e l1: 0 p2: 0 l2: 0].
    self oopAtPut: m i: self mJit v: (self stInt: -2 - e).
    ^e
  ]
  SysRtJit class >> sjTlocalInit: len [
    <lisp: ''sj-tlocal-init!''>
    | pc ok op x |
    pc := 0.
    ok := (Lisp at: ''stjit-nregions'') > 0 and: [((Lisp at: ''stjit-base'') - self cFixed) <= 64].
    op := 0.
    x := 0.
    [ok and: [pc < len]] whileTrue: [op := self sjByte: pc. (op = self opPushBlock or: [op = self opPushContext]) ifTrue: [ok := 0]. pc := pc + (Lisp call: ''op-length'' with: op)].
    [x < 256] whileTrue: [Memory u8At: (Lisp at: ''stjit-tc'') + x put: 0. x := x + 1].
    Lisp at: ''stjit-tlocal'' put: ok
  ]
  SysRtJit class >> stjitFail: m [
    <lisp: ''stjit-fail!''>
    <arg: #m type: ''Oop''>
    Lisp at: ''stjit-failures'' put: (Lisp at: ''stjit-failures'') + 1.
    self oopAtPut: m i: self mJit v: (self stInt: 0)
  ]
  SysRtJit class >> stjitSpecial: lit argc: argc super: super2 pc: pc sp: sp ic: ic ej: ej [
    <lisp: ''stjit-special!''>
    <barrier>
    "(barrière : le cache en ligne du site est en mémoire Lisp, hors du tas ; un jeune écrit le note
     dans mc-young, que la collecte mineure vide)"
    | cls p |
    Lisp at: ''ip-pc'' put: pc.
    Lisp at: ''ip-sp'' put: sp.
    (ic = 0 or: [self profCounting or: [self stepping or: [(Lisp at: ''fwd-live'')]]]) ifTrue: [(Lisp call: ''special-fast!'' with: lit with: argc) ifTrue: [^0]. ^self stjitSend: lit argc: argc super: super2 pc: pc sp: sp ic: ic ej: ej].
    cls := self oopClass: (self oopAt: (Lisp at: ''ip-ctx'') i: sp - (argc + 1)).
    p := Lisp call: ''special-cached'' with: cls with: (self oopAt: (Lisp at: ''ip-lits'') i: lit) with: argc.
    p ifTrue: [(self isYoung: cls) ifTrue: [Lisp at: ''mc-young'' put: 1]. Memory at: ic put: cls. Memory at: ic + 8 put: ej. Memory at: ic + 16 put: p. Memory at: ic + 24 put: (Lisp at: ''mc-epoch'')].
    (p and: [Lisp call: ''run-prim!'' with: p with: argc]) ifTrue: [^0].
    Memory at: ic put: 0.
    ^self stjitSend: lit argc: argc super: super2 pc: pc sp: sp ic: ic ej: ej
  ]
  SysRtJit class >> methPrim: m [
    <inline>
    <arg: #m type: ''Oop''>
    ^self intVal: (self oopAt: m i: 7)
  ]
  SysRtJit class >> isFrozen: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(self isPtr: o) and: [(Memory at: o + 16) bitAnd: 8]
  ]
  SysRtJit class >> methCode: m [
    <inline>
    <arg: #m type: ''Oop''>
    <returns: ''Oop''>
    ^self oopAt: m i: 4
  ]
  SysRtJit class >> methOwner: m [
    <inline>
    <arg: #m type: ''Oop''>
    <returns: ''Oop''>
    ^self oopAt: m i: 6
  ]
  SysRtJit class >> argSlot: argc i: i [
    <inline>
    ^(Lisp at: ''ip-sp'') - ((argc - i) + 1)
  ]
  SysRtJit class >> push: v [
    <arg: #v type: ''Oop''>
    self ctxAtPut: (Lisp at: ''ip-ctx'') i: (Lisp at: ''ip-sp'') v: v.
    Lisp at: ''ip-sp'' put: (Lisp at: ''ip-sp'') + 1
  ]
  SysRtJit class >> barrier: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^((Memory at: o + 16) bitAnd: 72) ifTrue: [Lisp call: ''barrier-hit!'' with: o] ifFalse: [0]
  ]
  SysRtJit class >> oopSize: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(Memory at: o + 16) >> 8
  ]
  SysRtJit class >> methNargs: m [
    <inline>
    <arg: #m type: ''Oop''>
    ^self intVal: (self oopAt: m i: 0)
  ]
  SysRtJit class >> methNtemps: m [
    <inline>
    <arg: #m type: ''Oop''>
    ^self intVal: (self oopAt: m i: 1)
  ]
  SysRtJit class >> isYoung: v [
    <inline>
    <arg: #v type: ''Oop''>
    ^(v >= (Lisp at: ''nur-lo'')) and: [(v < (Lisp at: ''nur-hi'')) and: [self isPtr: v]]
  ]
  SysRtJit class >> oopClass: o [
    <inline>
    <arg: #o type: ''Oop''>
    <returns: ''Oop''>
    ^(o bitAnd: 3) = 0 ifTrue: [(Memory at: o) as: ''Oop''] ifFalse: [(o bitAnd: 1) = 1 ifTrue: [Lisp at: ''cls-smallint''] ifFalse: [Lisp at: ''cls-smallfloat'']]
  ]
  SysRtJit class >> oopByteAtPut: o i: i v: v [
    <inline>
    <arg: #o type: ''Oop''>
    ^Memory u8At: (o + 24) + i put: v
  ]
  SysRtJit class >> methStack: m [
    <inline>
    <arg: #m type: ''Oop''>
    ^self intVal: (self oopAt: m i: 2)
  ]
  SysRtJit class >> isFitsInt: r [
    <inline>
    ^((r << 1) >> 1) = r
  ]
  SysRtJit class >> isImm: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^o bitAnd: 3
  ]
  SysRtJit class >> oopFmt: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(Memory at: o + 16) bitAnd: 3
  ]
  SysRtJit class >> oopAt: o i: i [
    <inline>
    <arg: #o type: ''Oop''>
    <returns: ''Oop''>
    ^(Memory at: o + ((i + 3) * 8)) as: ''Oop''
  ]
  SysRtJit class >> methLits: m [
    <inline>
    <arg: #m type: ''Oop''>
    <returns: ''Oop''>
    ^self oopAt: m i: 3
  ]
  SysRtJit class >> oopAtPut: o i: i v: v [
    <inline>
    <barrier>
    <arg: #o type: ''Oop''>
    <arg: #v type: ''Oop''>
    | p |
    p := o + (24 + (8 * i)).
    Memory at: p put: v.
    ^Lisp call: ''wb-at!'' with: o with: p with: v
  ]
  SysRtJit class >> fwd: v [
    <inline>
    <arg: #v type: ''Oop''>
    <returns: ''Oop''>
    ^(Lisp at: ''fwd-live'') ifTrue: [(Lisp call: ''fwd-chase'' with: v) as: ''Oop''] ifFalse: [v]
  ]
  SysRtJit class >> stBool: b [
    <inline>
    <returns: ''Oop''>
    ^b ifTrue: [Lisp at: ''st-true''] ifFalse: [Lisp at: ''st-false'']
  ]
  SysRtJit class >> isPtr: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(o bitAnd: 3) not
  ]
  SysRtJit class >> isInt: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^o bitAnd: 1
  ]
  SysRtJit class >> oopByteAt: o i: i [
    <inline>
    <arg: #o type: ''Oop''>
    ^Memory u8At: (o + 24) + i
  ]
  SysRtJit class >> ctxAtPut: o i: i v: v [
    <inline>
    <barrier>
    <arg: #o type: ''Oop''>
    <arg: #v type: ''Oop''>
    ^Memory at: o + ((i + 3) * 8) put: v
  ]
  SysRtJit class >> methSel: m [
    <inline>
    <arg: #m type: ''Oop''>
    <returns: ''Oop''>
    ^self oopAt: m i: 5
  ]
  SysRtJit class >> max: a b: b [
    <inline>
    ^a > b ifTrue: [a] ifFalse: [b]
  ]
  SysRtJit class >> isFwdReplaced: v [
    <inline>
    <arg: #v type: ''Oop''>
    ^(self isPtr: v) and: [(Memory at: v + 16) bitAnd: 32]
  ]
  SysRtJit class >> intVal: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^o >> 1
  ]
  SysRtJit class >> arg: argc i: i [
    <inline>
    <returns: ''Oop''>
    ^self oopAt: (Lisp at: ''ip-ctx'') i: (self argSlot: argc i: i)
  ]
  SysRtJit class >> min: a b: b [
    <inline>
    ^a < b ifTrue: [a] ifFalse: [b]
  ]
  SysRtJit class >> isFloat: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(o bitAnd: 7) = 2
  ]
  SysRtJit class >> stInt: n [
    <inline>
    <returns: ''Oop''>
    ^((n << 1) bitOr: 1) as: ''Oop''
  ]
  SysRtJit class >> primReturn: argc v: v [
    <inline>
    <arg: #v type: ''Oop''>
    Lisp at: ''ip-sp'' put: (Lisp at: ''ip-sp'') - (argc + 1).
    self push: v.
    ^1
  ]
  SysRtJit class >> opJumpTrue [ <constant> ^22 ]
  SysRtJit class >> opIntArith [ <constant> ^33 ]
  SysRtJit class >> opPushNil [ <constant> ^1 ]
  SysRtJit class >> opStoreTemp [ <constant> ^9 ]
  SysRtJit class >> opStoreIvar [ <constant> ^10 ]
  SysRtJit class >> opDup [ <constant> ^14 ]
  SysRtJit class >> mNtemps [ <constant> ^1 ]
  SysRtJit class >> cMethod [ <constant> ^3 ]
  SysRtJit class >> opIrqReturn [ <constant> ^24 ]
  SysRtJit class >> stjitMaxNest [ <constant> ^100 ]
  SysRtJit class >> cRcv [ <constant> ^4 ]
  SysRtJit class >> opPop [ <constant> ^13 ]
  SysRtJit class >> metaEscaped [ <constant> ^128 ]
  SysRtJit class >> opSuperSend [ <constant> ^16 ]
  SysRtJit class >> mLits [ <constant> ^3 ]
  SysRtJit class >> kPair [ <constant> ^2 ]
  SysRtJit class >> quickGetter [ <constant> ^-2 ]
  SysRtJit class >> opCount [ <constant> ^34 ]
  SysRtJit class >> cPc [ <constant> ^1 ]
  SysRtJit class >> opReturnHome [ <constant> ^27 ]
  SysRtJit class >> opStoreGlobal [ <constant> ^11 ]
  SysRtJit class >> opReturnTop [ <constant> ^17 ]
  SysRtJit class >> opBlockReturn [ <constant> ^19 ]
  SysRtJit class >> kByte [ <constant> ^1 ]
  SysRtJit class >> cSp [ <constant> ^2 ]
  SysRtJit class >> quickSetter [ <constant> ^-1000 ]
  SysRtJit class >> opJump [ <constant> ^20 ]
  SysRtJit class >> metaFrozen [ <constant> ^8 ]
  SysRtJit class >> opStoreOuter [ <constant> ^12 ]
  SysRtJit class >> cFixed [ <constant> ^6 ]
  SysRtJit class >> opStoreIvarOf [ <constant> ^31 ]
  SysRtJit class >> stjitArenaMask [ <constant> ^1048575 ]
  SysRtJit class >> mNargs [ <constant> ^0 ]
  SysRtJit class >> opPushLit [ <constant> ^4 ]
  SysRtJit class >> cSender [ <constant> ^0 ]
  SysRtJit class >> clsFixed [ <constant> ^3 ]
  SysRtJit class >> opDiscardReturn [ <constant> ^25 ]
  SysRtJit class >> spCacheSize [ <constant> ^256 ]
  SysRtJit class >> opPushOuter [ <constant> ^8 ]
  SysRtJit class >> opTestClass [ <constant> ^29 ]
  SysRtJit class >> mStack [ <constant> ^2 ]
  SysRtJit class >> opSendSpecial [ <constant> ^28 ]
  SysRtJit class >> opPushFalse [ <constant> ^3 ]
  SysRtJit class >> opPushTrue [ <constant> ^2 ]
  SysRtJit class >> mJit [ <constant> ^11 ]
  SysRtJit class >> opSend [ <constant> ^15 ]
  SysRtJit class >> opReturnSelf [ <constant> ^18 ]
  SysRtJit class >> opPushSelf [ <constant> ^0 ]
  SysRtJit class >> opPushGlobal [ <constant> ^7 ]
  SysRtJit class >> mPrim [ <constant> ^7 ]
  SysRtJit class >> opSendArith [ <constant> ^26 ]
  SysRtJit class >> mCode [ <constant> ^4 ]
  SysRtJit class >> fmtPtr [ <constant> ^0 ]
  SysRtJit class >> opPushContext [ <constant> ^32 ]
  SysRtJit class >> cOuter [ <constant> ^5 ]
  SysRtJit class >> stjitDefaultThreshold [ <constant> ^10000 ]
  SysRtJit class >> quickSelf [ <constant> ^-1 ]
  SysRtJit class >> metaWatched [ <constant> ^64 ]
  SysRtJit class >> opPushTemp [ <constant> ^5 ]
  SysRtJit class >> opPushBlock [ <constant> ^23 ]
  SysRtJit class >> opPushIvar [ <constant> ^6 ]
  SysRtJit class >> opJumpFalse [ <constant> ^21 ]
  SysRtJit class >> opPushIvarOf [ <constant> ^30 ]
  "épique #437, étape 3 : traduction d''une SsaMethod (octets de l''IR, placement dans la version) en
   jetons pour l''assembleur, sans texte. La version liée la porte dans sa table des points ; la
   primitive de liaison (miroir racine) l''appelle. ssaCheck:opt: d''abord : formes, tailles et chaque
   indice qui deviendrait une adresse (case dans le cadre de la version, littéral de la version,
   argument, variable d''instance du receveur), opérandes des octets de l''IR ; puis ssaEmit: émet les
   jetons d''après la forme rangée par SsaPlan. Champs lus : SsaMethod (9 champs) code 1, littéraux 2,
   placement 8 ; SsaPlacement (19 champs) dans l''ordre de sa déclaration"
  SysRtJit class >> ssaInt: a k: k [
    <inline>
    <arg: #a type: ''Oop''>
    ^self intVal: (self oopAt: a i: k)
  ]
  SysRtJit class >> ssaPl: sm k: k [
    <inline>
    <arg: #sm type: ''Oop''>
    <returns: ''Oop''>
    ^self oopAt: (self oopAt: sm i: 8) i: k
  ]
  SysRtJit class >> ssaU8: sm p: p [
    <inline>
    <arg: #sm type: ''Oop''>
    ^Memory u8At: ((self oopAt: sm i: 1) as: ''Word'') + 24 + p
  ]
  SysRtJit class >> ssaU16: sm p: p [
    <inline>
    <arg: #sm type: ''Oop''>
    ^(self ssaU8: sm p: p) + ((self ssaU8: sm p: p + 1) << 8)
  ]
  "un tableau d''entiers de [lo, hi) (n : sa taille, ou -1 pour toute taille)"
  SysRtJit class >> isSsaInts: a n: n lo: lo hi: hi [
    <lisp: ''ssa-ints?''>
    <arg: #a type: ''Oop''>
    | k x |
    (Lisp call: ''ptr-array?'' with: a) ifFalse: [^0].
    (n >= 0 and: [(self oopSize: a) ~= n]) ifTrue: [^0].
    k := 0.
    [k < (self oopSize: a)] whileTrue: [
      x := self oopAt: a i: k.
      (self isInt: x) ifFalse: [^0].
      ((self intVal: x) < lo or: [(self intVal: x) >= hi]) ifTrue: [^0].
      k := k + 1].
    ^1
  ]
  "un tableau de n tableaux d''entiers de [lo, hi)"
  SysRtJit class >> isSsaArrays: a n: n lo: lo hi: hi [
    <lisp: ''ssa-arrays?''>
    <arg: #a type: ''Oop''>
    | k |
    (Lisp call: ''ptr-array?'' with: a) ifFalse: [^0].
    (self oopSize: a) ~= n ifTrue: [^0].
    k := 0.
    [k < n] whileTrue: [(self isSsaInts: (self oopAt: a i: k) n: -1 lo: lo hi: hi) ifFalse: [^0]. k := k + 1].
    ^1
  ]
  "littéral l de l''IR : immédiat (nil, true, false, SmallInteger) ?"
  SysRtJit class >> isSsaImm: sm l: l [
    <lisp: ''ssa-imm?''>
    <arg: #sm type: ''Oop''>
    | x |
    x := self oopAt: (self oopAt: sm i: 2) i: l.
    ^(self isInt: x) or: [(x = (Lisp at: ''st-nil'')) or: [(x = (Lisp at: ''st-true'')) or: [x = (Lisp at: ''st-false'')]]]
  ]
  "littéral l de l''IR (borné) utilisable : immédiat, ou présent dans la version"
  SysRtJit class >> isSsaLit: sm l: l [
    <lisp: ''ssa-lit?''>
    <arg: #sm type: ''Oop''>
    l >= (self oopSize: (self oopAt: sm i: 2)) ifTrue: [^0].
    (self isSsaImm: sm l: l) ifTrue: [^1].
    ^(self ssaInt: (self ssaPl: sm k: 9) k: l) >= 0
  ]
  "longueur de l''instruction en p (opcode connu), 0 sinon"
  SysRtJit class >> ssaLen: sm p: p [
    <lisp: ''ssa-len''>
    <arg: #sm type: ''Oop''>
    | op |
    op := self ssaU8: sm p: p.
    (op = 2) ifTrue: [^1].
    (op = 3 or: [(op = 24) or: [op = 26]]) ifTrue: [^2].
    (op = 1 or: [(op = 4) or: [(op = 9) or: [(op = 10) or: [(op = 22) or: [(op = 23) or: [(op = 28) or: [(op = 32) or: [(op = 33) or: [(op = 34) or: [(op = 35) or: [op = 41]]]]]]]]]]]) ifTrue: [^3].
    (op = 11 or: [op = 43]) ifTrue: [^op = 11 ifTrue: [4] ifFalse: [3]].
    (op = 25 or: [op = 27]) ifTrue: [^4].
    (op = 6 or: [(op = 8) or: [(op = 16) or: [(op = 17) or: [(op = 18) or: [(op = 20) or: [(op = 21) or: [(op = 29) or: [op = 44]]]]]]]]) ifTrue: [^5].
    (op = 12) ifTrue: [^6].
    (op = 7 or: [(op = 13) or: [(op = 14) or: [(op = 15) or: [op = 31]]]]) ifTrue: [^7].
    (op = 5 or: [op = 40]) ifTrue: [^8 + (2 * (self ssaU8: sm p: p + 3))].
    (op = 30) ifTrue: [^4 + (2 * (self ssaU8: sm p: p + 3))].
    ^0
  ]
  "l''instruction en p produit-elle une valeur ?"
  SysRtJit class >> isSsaValued: op [
    <lisp: ''ssa-valued?''>
    ^(op <= 6 and: [op >= 1]) or: [((op >= 9) and: [op <= 11]) or: [((op >= 13) and: [op <= 18]) or: [(op = 20) or: [(op = 21) or: [(op = 22) or: [(op = 24) or: [(op = 26) or: [(op = 28) or: [(op = 40) or: [(op = 41) or: [op = 43]]]]]]]]]]]
  ]
  "opérandes d''une instruction (en p, de longueur n, la fin du code vérifiée) : valeurs < nv, littéraux
   utilisables, blocs < nb, argument, case < frame, variable d''instance < fixed"
  SysRtJit class >> isSsaOperands: sm p: p nv: nv nb: nb nargs: nargs frame: frame fixed: fixed [
    <lisp: ''ssa-operands?''>
    <arg: #sm type: ''Oop''>
    | op k n |
    op := self ssaU8: sm p: p.
    (op = 1 or: [(op = 4) or: [(op = 28) or: [op = 29]]]) ifTrue: [(self isSsaLit: sm l: (self ssaU16: sm p: p + 1)) ifFalse: [^0]].
    (op = 4 and: [(self isInt: (self oopAt: (self oopAt: sm i: 2) i: (self ssaU16: sm p: p + 1))) not]) ifTrue: [^0].
    ((op = 28 or: [op = 29]) and: [self isSsaImm: sm l: (self ssaU16: sm p: p + 1)]) ifTrue: [^0].
    op = 3 ifTrue: [((self ssaU8: sm p: p + 1) < 1 or: [(self ssaU8: sm p: p + 1) > nargs]) ifTrue: [^0]].
    (op = 24 or: [op = 25]) ifTrue: [(self ssaU8: sm p: p + 1) >= frame ifTrue: [^0]].
    (op = 26 or: [op = 27]) ifTrue: [(self ssaU8: sm p: p + 1) >= fixed ifTrue: [^0]].
    (op = 5 or: [op = 40]) ifTrue: [
      ((self isSsaLit: sm l: (self ssaU16: sm p: p + 1)) and: [(self isSsaImm: sm l: (self ssaU16: sm p: p + 1)) not]) ifFalse: [^0].
      n := self ssaU8: sm p: p + 3.
      k := 0.
      [k <= n] whileTrue: [(self ssaU16: sm p: p + 4 + (2 * k)) >= nv ifTrue: [^0]. k := k + 1].
      ^1].
    (op = 6 or: [op = 7]) ifTrue: [
      (self ssaU16: sm p: p + 1) >= nv ifTrue: [^0].
      ((self isSsaLit: sm l: (self ssaU16: sm p: p + 3)) and: [(self isSsaImm: sm l: (self ssaU16: sm p: p + 3)) not]) ifFalse: [^0].
      ^1].
    op = 30 ifTrue: [
      (self ssaU16: sm p: p + 1) >= nb ifTrue: [^0].
      n := self ssaU8: sm p: p + 3.
      n ~= (self oopSize: (self oopAt: (self ssaPl: sm k: 18) i: (self ssaU16: sm p: p + 1))) ifTrue: [^0].
      k := 0.
      [k < n] whileTrue: [(self ssaU16: sm p: p + 4 + (2 * k)) >= nv ifTrue: [^0]. k := k + 1].
      ^1].
    op = 31 ifTrue: [((self ssaU16: sm p: p + 1) >= nv or: [((self ssaU16: sm p: p + 3) >= nb) or: [(self ssaU16: sm p: p + 5) >= nb]]) ifTrue: [^0]. ^1].
    (op = 8 or: [(op = 9) or: [(op = 10) or: [(op = 11) or: [(op = 12) or: [(op = 21) or: [(op = 22) or: [(op = 32) or: [op = 34]]]]]]]]) ifTrue: [(self ssaU16: sm p: p + 1) >= nv ifTrue: [^0]].
    op = 12 ifTrue: [(self ssaU16: sm p: p + 4) >= nv ifTrue: [^0]].
    ((op >= 13 and: [op <= 18]) or: [op = 20]) ifTrue: [((self ssaU16: sm p: p + 1) >= nv or: [(self ssaU16: sm p: p + 3) >= nv]) ifTrue: [^0]].
    (op = 25 or: [op = 27]) ifTrue: [(self ssaU16: sm p: p + 2) >= nv ifTrue: [^0]].
    op = 29 ifTrue: [(self ssaU16: sm p: p + 3) >= nv ifTrue: [^0]].
    op = 44 ifTrue: [(self ssaU16: sm p: p + 3) >= nv ifTrue: [^0]].
    ^1
  ]
  "forme de la SsaMethod et de son placement pour la version opt ; 1 si la traduction peut se faire"
  SysRtJit class >> isSsaOk: sm opt: opt [
    <lisp: ''ssa-ok?''>
    <arg: #sm type: ''Oop''>
    <arg: #opt type: ''Oop''>
    | pl code frame nv nb ni nl vl cs nargs fixed p k np ni2 o next e |
    ((self isPtr: sm) and: [((self oopFmt: sm) = 0) and: [(self oopSize: sm) = 9]]) ifFalse: [^0].
    code := self oopAt: sm i: 1. pl := self oopAt: sm i: 8.
    ((self isPtr: code) and: [(self oopFmt: code) = 1]) ifFalse: [^0].
    (Lisp call: ''ptr-array?'' with: (self oopAt: sm i: 2)) ifFalse: [^0].
    ((self isPtr: pl) and: [((self oopFmt: pl) = 0) and: [(self oopSize: pl) = 19]]) ifFalse: [^0].
    k := 1.
    [k < 19] whileTrue: [(Lisp call: ''ptr-array?'' with: (self oopAt: pl i: k)) ifFalse: [^0]. k := k + 1].
    (self isInt: (self oopAt: pl i: 0)) ifFalse: [^0].
    frame := self intVal: (self oopAt: pl i: 0).
    nargs := self methNargs: opt.
    (frame < nargs or: [frame > (nargs + (self methNtemps: opt))]) ifTrue: [^0].
    nv := self oopSize: (self oopAt: pl i: 1).
    nb := self oopSize: (self oopAt: pl i: 3).
    ni := self oopSize: (self oopAt: pl i: 5).
    nl := self oopSize: (self oopAt: sm i: 2).
    vl := self oopSize: (self methLits: opt).
    cs := self oopSize: (self methCode: opt).
    fixed := Lisp call: ''class-fixed'' with: (self methOwner: opt).
    (nv > 4096 or: [(nb > 1024) or: [ni > 8192]]) ifTrue: [^0].
    (self isSsaInts: (self oopAt: pl i: 1) n: nv lo: -1 hi: frame) ifFalse: [^0].
    (self isSsaInts: (self oopAt: pl i: 2) n: nv lo: 0 hi: nv) ifFalse: [^0].
    (self isSsaInts: (self oopAt: pl i: 3) n: nb lo: -1 hi: cs) ifFalse: [^0].
    (self isSsaArrays: (self oopAt: pl i: 4) n: nb lo: 0 hi: nv) ifFalse: [^0].
    (self isSsaInts: (self oopAt: pl i: 5) n: ni lo: -1 hi: cs) ifFalse: [^0].
    (self isSsaInts: (self oopAt: pl i: 6) n: ni lo: -1 hi: nv) ifFalse: [^0].
    (self isSsaInts: (self oopAt: pl i: 7) n: ni lo: -1 hi: cs) ifFalse: [^0].
    (self isSsaArrays: (self oopAt: pl i: 8) n: ni lo: 0 hi: nv) ifFalse: [^0].
    (self isSsaInts: (self oopAt: pl i: 9) n: nl lo: -1 hi: vl) ifFalse: [^0].
    (self isSsaInts: (self oopAt: pl i: 10) n: nv lo: -3 - nargs hi: nl) ifFalse: [^0].
    (self isSsaInts: (self oopAt: pl i: 11) n: nb lo: -1 hi: 4096) ifFalse: [^0].
    (self isSsaInts: (self oopAt: pl i: 12) n: nb lo: 0 hi: 2) ifFalse: [^0].
    (self isSsaInts: (self oopAt: pl i: 13) n: ni lo: -1 hi: 4096) ifFalse: [^0].
    (self isSsaArrays: (self oopAt: pl i: 14) n: nb lo: 0 hi: 4096) ifFalse: [^0].
    (self isSsaInts: (self oopAt: pl i: 15) n: nb lo: 0 hi: 64) ifFalse: [^0].
    (self isSsaInts: (self oopAt: pl i: 17) n: ni lo: 0 hi: 10) ifFalse: [^0].
    (self isSsaArrays: (self oopAt: pl i: 18) n: nb lo: -1 hi: nv) ifFalse: [^0].
    "expressions : un littéral utilisable"
    k := 0.
    [k < nv] whileTrue: [
      e := self ssaInt: (self oopAt: pl i: 10) k: k.
      (e >= 0 and: [(self isSsaLit: sm l: e) not]) ifTrue: [^0].
      k := k + 1].
    "entrées : #(pc segment vivants résultat), vivants avec une case"
    k := 0.
    [k < (self oopSize: (self oopAt: pl i: 16))] whileTrue: [
      e := self oopAt: (self oopAt: pl i: 16) i: k.
      (Lisp call: ''ptr-array?'' with: e) ifFalse: [^0].
      (self oopSize: e) = 4 ifFalse: [^0].
      ((self isInt: (self oopAt: e i: 0)) and: [(self isInt: (self oopAt: e i: 1)) and: [self isInt: (self oopAt: e i: 3)]]) ifFalse: [^0].
      ((self ssaInt: e k: 1) < 0 or: [(self ssaInt: e k: 1) >= 4096]) ifTrue: [^0].
      ((self ssaInt: e k: 3) < -1 or: [(self ssaInt: e k: 3) >= nv]) ifTrue: [^0].
      (self isSsaInts: (self oopAt: e i: 2) n: -1 lo: 0 hi: nv) ifFalse: [^0].
      o := 0.
      [o < (self oopSize: (self oopAt: e i: 2))] whileTrue: [
        (self ssaInt: (self oopAt: pl i: 1) k: (self ssaInt: (self oopAt: e i: 2) k: o)) < 0 ifTrue: [^0].
        o := o + 1].
      k := k + 1].
    "octets de l''IR : en-tête, blocs, instructions dans le code, comptes, opérandes"
    cs := self oopSize: code.
    cs < 6 ifTrue: [^0].
    ((self ssaU8: sm p: 0) = 83 and: [(self ssaU8: sm p: 1) = 1]) ifFalse: [^0].
    ((self ssaU16: sm p: 2) = nb and: [(self ssaU16: sm p: 4) = nv]) ifFalse: [^0].
    p := 6. o := 0. next := 0. k := 0.
    [k < nb] whileTrue: [
      p >= cs ifTrue: [^0].
      np := self ssaU8: sm p: p.
      p := p + 1 + np + 2.
      p > cs ifTrue: [^0].
      next := next + np.
      ni2 := self ssaU16: sm p: p - 2.
      [ni2 > 0] whileTrue: [
        (p >= cs or: [o >= ni]) ifTrue: [^0].
        e := self ssaLen: sm p: p.
        (e = 0 or: [p + e > cs]) ifTrue: [^0].
        (self isSsaOperands: sm p: p nv: nv nb: nb nargs: nargs frame: frame fixed: fixed) ifFalse: [^0].
        (self isSsaValued: (self ssaU8: sm p: p)) ifTrue: [next := next + 1].
        "(chemin rapide : un envoi ordinaire à un argument seulement)"
        ((self ssaInt: (self oopAt: pl i: 17) k: o) > 0 and: [((self ssaU8: sm p: p) ~= 5) or: [(self ssaU8: sm p: p + 3) ~= 1]]) ifTrue: [^0].
        p := p + e. o := o + 1. ni2 := ni2 - 1].
      k := k + 1].
    ^(p = cs and: [(o = ni) and: [next = nv]])
  ]
  SysRtJit class >> ssaOff: k [ <inline> ^72 + (8 * k) ]
  "littéral l de l''IR"
  SysRtJit class >> ssaLitEmit: sm l: l [
    <lisp: ''ssa-lit-emit!''>
    <arg: #sm type: ''Oop''>
    | x |
    x := self oopAt: (self oopAt: sm i: 2) i: l.
    x = (Lisp at: ''st-nil'') ifTrue: [^self sj: ''st-nil''].
    x = (Lisp at: ''st-true'') ifTrue: [^self sj: ''st-true''].
    x = (Lisp at: ''st-false'') ifTrue: [^self sj: ''st-false''].
    (self isInt: x) ifTrue: [^self sjn: (x as: ''Word'')].
    self sj: ''(load (+ l ''.
    self sjn: 24 + (8 * (self ssaInt: (self ssaPl: sm k: 9) k: l)).
    ^self sj: ''))''
  ]
  "expression de la valeur v"
  SysRtJit class >> ssaV: sm v: v [
    <lisp: ''ssa-v!''>
    <arg: #sm type: ''Oop''>
    | r e |
    r := self ssaInt: (self ssaPl: sm k: 2) k: v.
    e := self ssaInt: (self ssaPl: sm k: 10) k: r.
    e >= 0 ifTrue: [^self ssaLitEmit: sm l: e].
    e = -2 ifTrue: [^self sj: ''s''].
    e < -2 ifTrue: [self sj: ''(load (+ c ''. self sjn: (self ssaOff: -3 - e). ^self sj: ''))''].
    self sj: ''v''.
    ^self sjn: r
  ]
  SysRtJit class >> ssaRep: sm v: v [ <inline> <arg: #sm type: ''Oop''> ^self ssaInt: (self ssaPl: sm k: 2) k: v ]
  SysRtJit class >> ssaFrame: sm [ <inline> <arg: #sm type: ''Oop''> ^self ssaInt: (self oopAt: sm i: 8) k: 0 ]
  "range dans leurs cases les valeurs du tableau live (celles qui en ont une)"
  SysRtJit class >> ssaFlush: sm live: live [
    <lisp: ''ssa-flush!''>
    <arg: #sm type: ''Oop''>
    <arg: #live type: ''Oop''>
    | k v r |
    k := 0.
    [k < (self oopSize: live)] whileTrue: [
      v := self ssaInt: live k: k.
      r := self ssaInt: (self ssaPl: sm k: 1) k: v.
      r >= 0 ifTrue: [self sj: '' (store (+ c ''. self sjn: (self ssaOff: r). self sj: '') v''. self sjn: v. self sj: '')''].
      k := k + 1].
    ^0
  ]
  "rend la main à la version au début du code de l''instruction o"
  SysRtJit class >> ssaExit: sm o: o [
    <lisp: ''ssa-exit!''>
    <arg: #sm type: ''Oop''>
    | top |
    top := self ssaInt: (self ssaPl: sm k: 6) k: o.
    self ssaFlush: sm live: (self oopAt: (self ssaPl: sm k: 8) i: o).
    top >= 0 ifTrue: [self sj: '' (store (+ c ''. self sjn: (self ssaOff: (self ssaFrame: sm)). self sj: '') ''. self ssaV: sm v: top. self sj: '')''].
    self sj: '' (set! ip-pc ''. self sjn: (self ssaInt: (self ssaPl: sm k: 5) k: o).
    self sj: '') (set! ip-sp ''. self sjn: 6 + (self ssaFrame: sm) + (top < 0 ifTrue: [0] ifFalse: [1]).
    ^self sj: '') (return 0)''
  ]
  "sortie conditionnelle : (if (not ...) (begin sortie)), la condition déjà écrite jusqu''à (if (not"
  SysRtJit class >> ssaExitEnd: sm o: o [
    <lisp: ''ssa-exit-end!''>
    <arg: #sm type: ''Oop''>
    self sj: '') (begin''.
    self ssaExit: sm o: o.
    ^self sj: ''))''
  ]
  "chemin rapide f (1 + 2 - 3 * 4 < 5 <= 6 > 7 >= 8 = 9 ~=) sur les valeurs x et y"
  SysRtJit class >> ssaFast: sm f: f x: x y: y [
    <lisp: ''ssa-fast!''>
    <arg: #sm type: ''Oop''>
    f = 1 ifTrue: [self sj: ''(+? ''. self ssaV: sm v: x. self sj: '' (- ''. self ssaV: sm v: y. ^self sj: '' 1) 0)''].
    f = 2 ifTrue: [self sj: ''(-? ''. self ssaV: sm v: x. self sj: '' (- ''. self ssaV: sm v: y. ^self sj: '' 1) 0)''].
    f = 3 ifTrue: [self sj: ''(let ((t (*? (>> ''. self ssaV: sm v: x. self sj: '' 1) (- ''. self ssaV: sm v: y. ^self sj: '' 1) 1))) (if (= t 1) 0 (| t 1)))''].
    f = 4 ifTrue: [self sj: ''(if (< ''].
    f = 5 ifTrue: [self sj: ''(if (<= ''].
    f = 6 ifTrue: [self sj: ''(if (> ''].
    f = 7 ifTrue: [self sj: ''(if (>= ''].
    f = 8 ifTrue: [self sj: ''(if (= ''].
    f = 9 ifTrue: [self sj: ''(if (!= ''].
    self ssaV: sm v: x. self sj: '' ''. self ssaV: sm v: y.
    ^self sj: '') st-true st-false)''
  ]
  "(set! vR ...) : début"
  SysRtJit class >> ssaSet: sm r: r [
    <lisp: ''ssa-set!''>
    <arg: #sm type: ''Oop''>
    self sj: '' (set! v''. self sjn: (self ssaRep: sm v: r). ^self sj: '' ''
  ]
  "envoi (op 5, ou 40 à super) en p, instruction o, résultat r ; rend le nombre de sites"
  SysRtJit class >> ssaSend: sm p: p o: o r: r sites: sites [
    <lisp: ''ssa-send!''>
    <arg: #sm type: ''Oop''>
    | op argc f k rr fr n |
    op := self ssaU8: sm p: p.
    argc := self ssaU8: sm p: p + 3.
    f := self ssaInt: (self ssaPl: sm k: 17) k: o.
    rr := self ssaRep: sm v: r.
    fr := self ssaFrame: sm.
    n := sites.
    f > 0 ifTrue: [
      self sj: '' (set! v''. self sjn: rr. self sj: '' (if (& (& ''.
      self ssaV: sm v: (self ssaU16: sm p: p + 4). self sj: '' ''. self ssaV: sm v: (self ssaU16: sm p: p + 6).
      self sj: '') 1) ''. self ssaFast: sm f: f x: (self ssaU16: sm p: p + 4) y: (self ssaU16: sm p: p + 6). self sj: '' 0))''.
      self sj: '' (if (not v''. self sjn: rr. self sj: '') (begin''].
    self ssaFlush: sm live: (self oopAt: (self ssaPl: sm k: 8) i: o).
    k := 0.
    [k <= argc] whileTrue: [
      self sj: '' (store (+ c ''. self sjn: (self ssaOff: fr + k). self sj: '') ''. self ssaV: sm v: (self ssaU16: sm p: p + 4 + (2 * k)). self sj: '')''.
      k := k + 1].
    "(stjit-send! fait gc-check! avant de relever gc-moves : il rend 0 même quand une collecte a déplacé
      le contexte, le receveur ou les littéraux ; l''envoi est fait, la reprise relit les cases)"
    self sj: '' (if (or (stjit-send! ''. self sjn: (self ssaInt: (self ssaPl: sm k: 9) k: (self ssaU16: sm p: p + 1)).
    self sj: '' ''. self sjn: argc.
    self sj: (op = 40 ifTrue: ['' 1 ''] ifFalse: ['' 0 '']).
    self sjn: (self ssaInt: (self ssaPl: sm k: 7) k: o). self sj: '' ''. self sjn: 6 + fr + argc + 1. self sj: '' ''.
    "(un envoi à super n''a pas de cache en ligne : stjit-send! chercherait par la classe du receveur ;
      au plus 256 sites comme la traduction des bytecodes (sjSite:) : la zone de la traduction dans
      stjit-arena tient au-delà du masque 8192 octets, 256 caches de 32 octets ; plus loin, un cache
      écrirait hors de l''arène, dans la mémoire Lisp qui la suit)"
    (op = 40 or: [n > 255]) ifTrue: [self sj: ''0''] ifFalse: [self sj: ''(+ ib ''. self sjn: 32 * n. self sj: '')''. n := n + 1].
    self sj: '' ej) (!= gc-moves g)) (return 1))''.
    self sj: '' (set! v''. self sjn: rr. self sj: '' (load (+ c ''. self sjn: (self ssaOff: fr). self sj: '')))''.
    f > 0 ifTrue: [self sj: ''))''].
    ^n
  ]
  "instruction en p (instruction o, résultat r s''il y en a un) ; rend le nombre de sites"
  SysRtJit class >> ssaInstr: sm p: p o: o r: r sites: sites [
    <lisp: ''ssa-instr!''>
    <arg: #sm type: ''Oop''>
    | op k n ps t fr |
    op := self ssaU8: sm p: p.
    fr := self ssaFrame: sm.
    (op <= 4 or: [(op = 9) or: [(op = 10) or: [op = 22]]]) ifTrue: [^sites].
    (op = 5 or: [op = 40]) ifTrue: [^self ssaSend: sm p: p o: o r: r sites: sites].
    (op >= 13 and: [op <= 18]) ifTrue: [
      self ssaSet: sm r: r.
      self ssaFast: sm f: (op <= 15 ifTrue: [op - 12] ifFalse: [op = 18 ifTrue: [8] ifFalse: [op - 12]]) x: (self ssaU16: sm p: p + 1) y: (self ssaU16: sm p: p + 3).
      self sj: '')''.
      op <= 15 ifTrue: [self sj: '' (if (not v''. self sjn: (self ssaRep: sm v: r). self ssaExitEnd: sm o: o].
      ^sites].
    op = 20 ifTrue: [
      self sj: '' (set! v''. self sjn: (self ssaRep: sm v: r). self sj: '' (if (= ''. self ssaV: sm v: (self ssaU16: sm p: p + 1). self sj: '' ''. self ssaV: sm v: (self ssaU16: sm p: p + 3).
      self sj: '') st-true (if fwd-live 0 st-false)))''.
      self sj: '' (if (not v''. self sjn: (self ssaRep: sm v: r). self ssaExitEnd: sm o: o.
      ^sites].
    (op = 6 or: [op = 7]) ifTrue: [
      op = 6 ifTrue: [self ssaSet: sm r: r. self sj: ''(if ''] ifFalse: [self sj: '' (if (not ''].
      self sj: ''(= (oop-class ''. self ssaV: sm v: (self ssaU16: sm p: p + 1). self sj: '') ''. self ssaLitEmit: sm l: (self ssaU16: sm p: p + 3). self sj: '')''.
      op = 6 ifTrue: [self sj: '' st-true st-false))''] ifFalse: [self ssaExitEnd: sm o: o].
      ^sites].
    op = 8 ifTrue: [self sj: '' (if (not (& ''. self ssaV: sm v: (self ssaU16: sm p: p + 1). self sj: '' 1)''. self ssaExitEnd: sm o: o. ^sites].
    op = 21 ifTrue: [
      self sj: '' (if (not (or (= ''. self ssaV: sm v: (self ssaU16: sm p: p + 1). self sj: '' st-true) (= ''. self ssaV: sm v: (self ssaU16: sm p: p + 1). self sj: '' st-false))''.
      self ssaExitEnd: sm o: o.
      ^sites].
    "(interruption livrée sur place, entre sti et cli, l''état rangé comme à une sortie)"
    op = 23 ifTrue: [
      self sj: '' (if (irq-wanted) (begin''.
      self ssaFlush: sm live: (self oopAt: (self ssaPl: sm k: 8) i: o).
      self sj: '' (set! ip-pc ''. self sjn: (self ssaInt: (self ssaPl: sm k: 5) k: o). self sj: '') (set! ip-sp ''. self sjn: 6 + fr.
      self sj: '') (sti) (cli) (if (or (!= ip-ctx c) (!= gc-moves g)) (return 1))))''.
      ^sites].
    op = 11 ifTrue: [self ssaSet: sm r: r. self sj: ''(load (+ ''. self ssaV: sm v: (self ssaU16: sm p: p + 1). self sj: '' ''. self sjn: 24 + (8 * (self ssaU8: sm p: p + 3)). self sj: '')))''. ^sites].
    op = 26 ifTrue: [self ssaSet: sm r: r. self sj: ''(load (+ s ''. self sjn: 24 + (8 * (self ssaU8: sm p: p + 1)). self sj: '')))''. ^sites].
    (op = 12 or: [op = 27]) ifTrue: [
      k := op = 12 ifTrue: [self ssaU8: sm p: p + 3] ifFalse: [self ssaU8: sm p: p + 1].
      self sj: '' (if (& (load (+ ''. op = 12 ifTrue: [self ssaV: sm v: (self ssaU16: sm p: p + 1)] ifFalse: [self sj: ''s'']. self sj: '' 16)) 72) (begin''.
      self ssaExit: sm o: o. self sj: ''))''.
      self sj: '' (let ((u ''. self ssaV: sm v: (op = 12 ifTrue: [self ssaU16: sm p: p + 4] ifFalse: [self ssaU16: sm p: p + 2]).
      self sj: '') (k ''. op = 12 ifTrue: [self ssaV: sm v: (self ssaU16: sm p: p + 1)] ifFalse: [self sj: ''s''].
      self sj: '')) (store (+ k ''. self sjn: 24 + (8 * k). self sj: '') u) (wb-at! k (+ k ''. self sjn: 24 + (8 * k). self sj: '') u))''.
      ^sites].
    op = 24 ifTrue: [self ssaSet: sm r: r. self sj: ''(load (+ c ''. self sjn: (self ssaOff: (self ssaU8: sm p: p + 1)). self sj: '')))''. ^sites].
    op = 25 ifTrue: [self sj: '' (store (+ c ''. self sjn: (self ssaOff: (self ssaU8: sm p: p + 1)). self sj: '') ''. self ssaV: sm v: (self ssaU16: sm p: p + 2). self sj: '')''. ^sites].
    op = 28 ifTrue: [self ssaSet: sm r: r. self sj: ''(load (+ ''. self ssaLitEmit: sm l: (self ssaU16: sm p: p + 1). self sj: '' 32)))''. ^sites].
    op = 29 ifTrue: [
      "(#337 : association gelée : sortie vers l''interpréteur, comme storeivar)"
      self sj: '' (if (& (load (+ ''. self ssaLitEmit: sm l: (self ssaU16: sm p: p + 1). self sj: '' 16)) 8) (begin''.
      self ssaExit: sm o: o. self sj: ''))''.
      self sj: '' (let ((u ''. self ssaV: sm v: (self ssaU16: sm p: p + 3). self sj: '') (k ''. self ssaLitEmit: sm l: (self ssaU16: sm p: p + 1).
      self sj: '')) (store (+ k 32) u) (wb-at! k (+ k 32) u))''.
      ^sites].
    op = 30 ifTrue: [
      t := self ssaU16: sm p: p + 1.
      ps := self oopAt: (self ssaPl: sm k: 18) i: t.
      n := self oopSize: ps.
      n > 0 ifTrue: [
        self sj: '' (let (''.
        k := 0.
        [k < n] whileTrue: [self sj: ''(t''. self sjn: k + 1. self sj: '' ''. self ssaV: sm v: (self ssaU16: sm p: p + 4 + (2 * k)). self sj: '')''. k := k + 1].
        self sj: '')''.
        k := 0.
        [k < n] whileTrue: [(self ssaInt: ps k: k) >= 0 ifTrue: [self sj: '' (set! v''. self sjn: (self ssaInt: ps k: k). self sj: '' t''. self sjn: k + 1. self sj: '')'']. k := k + 1].
        self sj: '')''].
      self sj: '' (set! b ''. self sjn: (self ssaInt: (self ssaPl: sm k: 11) k: t). self sj: '')''.
      ^sites].
    op = 31 ifTrue: [
      self sj: '' (if (= ''. self ssaV: sm v: (self ssaU16: sm p: p + 1). self sj: '' st-true) (set! b ''. self sjn: (self ssaInt: (self ssaPl: sm k: 11) k: (self ssaU16: sm p: p + 3)).
      self sj: '') (set! b ''. self sjn: (self ssaInt: (self ssaPl: sm k: 11) k: (self ssaU16: sm p: p + 5)). self sj: ''))''.
      ^sites].
    op = 32 ifTrue: [
      self sj: '' (begin (set! ip-pc ''. self sjn: (self ssaInt: (self ssaPl: sm k: 5) k: o). self sj: '') (set! ip-sp ''. self sjn: 6 + fr.
      self sj: '') (finish-return! ''. self ssaV: sm v: (self ssaU16: sm p: p + 1). self sj: '') (return 1))''.
      ^sites].
    "le reste (fermetures, contextes englobants, retour non local, désoptimisation) : la version le fait"
    self ssaExit: sm o: o.
    ^sites
  ]
  "texte d''une traduction pour la mise au point : stjit-dump à 1 (LispEnvironment runtime swapGlobal:
   ''stjit-dump'' with: 1), sur la sortie standard ; sinon le chemin (chaîne C) d''un fichier"
  SysRtJit class >> stjitDump: t [
    <lisp: ''stjit-dump!''>
    (Lisp at: ''stjit-dump'') = 1 ifTrue: [SysRtBase putStr: (SysRtBase sbStr: t). ^Sys putChar: 10].
    ^Sys op: 13 p1: (Lisp at: ''stjit-dump'') l1: (SysRtBase strlen: (Lisp at: ''stjit-dump'')) p2: (SysRtBase sbStr: t) l2: (SysRtBase sbLen: t)
  ]
  "jetons de la traduction de sm (vérifiée par isSsaOk:opt:)"
  SysRtJit class >> ssaEmit: sm [
    <lisp: ''ssa-emit!''>
    <arg: #sm type: ''Oop''>
    | pl nv nb k e o p next np ni sites x fr |
    pl := self oopAt: sm i: 8.
    fr := self ssaFrame: sm.
    nv := self oopSize: (self oopAt: pl i: 1).
    nb := self oopSize: (self oopAt: pl i: 3).
    self sj: ''(define (stjit-fir)
  (let ((c ip-ctx) (l ip-lits) (s 0) (pc ip-pc) (ej ip-jit) (g gc-moves) (b -1) (ib (+ stjit-arena (stjit-zone ip-jit)))''.
    k := 0.
    [k < nv] whileTrue: [
      ((self ssaRep: sm v: k) = k and: [(self ssaInt: (self oopAt: pl i: 10) k: k) = -1]) ifTrue: [self sj: '' (v''. self sjn: k. self sj: '' 0)''].
      k := k + 1].
    self sj: '')
    (set! s (load (+ c 56)))''.
    k := 0.
    [k < (self oopSize: (self oopAt: pl i: 16))] whileTrue: [
      e := self oopAt: (self oopAt: pl i: 16) i: k.
      self sj: ''
    (if (= pc ''. self sjn: (self ssaInt: e k: 0). self sj: '') (begin''.
      o := 0.
      [o < (self oopSize: (self oopAt: e i: 2))] whileTrue: [
        x := self ssaInt: (self oopAt: e i: 2) k: o.
        self sj: '' (set! v''. self sjn: x. self sj: '' (load (+ c ''. self sjn: (self ssaOff: (self ssaInt: (self oopAt: pl i: 1) k: x)). self sj: '')))''.
        o := o + 1].
      (self ssaInt: e k: 3) >= 0 ifTrue: [self sj: '' (set! v''. self sjn: (self ssaInt: e k: 3). self sj: '' (load (+ c ''. self sjn: (self ssaOff: fr). self sj: '')))''].
      self sj: '' (set! b ''. self sjn: (self ssaInt: e k: 1). self sj: '')))''.
      k := k + 1].
    self sj: ''
    (if (< b 0) (return 0))
    (while 1''.
    p := 6. o := 0. next := 0. sites := 0. k := 0.
    [k < nb] whileTrue: [
      np := self ssaU8: sm p: p.
      next := next + np.
      p := p + 1 + np.
      ni := self ssaU16: sm p: p.
      p := p + 2.
      (self ssaInt: (self oopAt: pl i: 12) k: k) = 1 ifTrue: [
        e := self oopAt: (self oopAt: pl i: 14) i: k.
        x := 0.
        [x < (self oopSize: e)] whileTrue: [
          self sj: ''
(while (and (>= b ''. self sjn: (self ssaInt: (self oopAt: pl i: 11) k: k). self sj: '') (<= b ''. self sjn: (self ssaInt: e k: x). self sj: ''))''.
          x := x + 1].
        self sj: ''
(if (= b ''. self sjn: (self ssaInt: (self oopAt: pl i: 11) k: k). self sj: '') (begin''].
      [ni > 0] whileTrue: [
        (self ssaInt: (self oopAt: pl i: 12) k: k) = 1 ifTrue: [
          sites := self ssaInstr: sm p: p o: o r: next sites: sites.
          x := self ssaInt: (self oopAt: pl i: 13) k: o.
          x >= 0 ifTrue: [self sj: '' (set! b ''. self sjn: x. self sj: '')))
(if (= b ''. self sjn: x. self sj: '') (begin'']].
        (self isSsaValued: (self ssaU8: sm p: p)) ifTrue: [next := next + 1].
        p := p + (self ssaLen: sm p: p).
        o := o + 1.
        ni := ni - 1].
      (self ssaInt: (self oopAt: pl i: 12) k: k) = 1 ifTrue: [
        self sj: ''))''.
        x := self ssaInt: (self oopAt: pl i: 15) k: k.
        [x > 0] whileTrue: [self sj: '')''. x := x - 1]].
      k := k + 1].
    self sj: '')
    0))
stjit-fir
''.
    ^sites
  ]
  "entrée de la traduction de la SsaMethod sm pour la version opt, ou -1"
  SysRtJit class >> ssaTranslate: sm opt: opt [
    <lisp: ''ssa-translate!''>
    <arg: #sm type: ''Oop''>
    <arg: #opt type: ''Oop''>
    | e |
    (self isSsaOk: sm opt: opt) ifFalse: [^-1].
    Lisp call: ''stjit-asm-begin'' with: ((Lisp at: ''stjit-dump'') ~= 0 ifTrue: [2] ifFalse: [1]).
    (self ssaEmit: sm) > 256 ifTrue: [^-1].
    (Lisp at: ''stjit-dump'') ifTrue: [self stjitDump: (Lisp call: ''stjit-asm-text'')].
    Sys op: 89 p1: 0 l1: 1 p2: 0 l2: 0.
    e := Lisp call: ''stjit-asm-run''.
    Sys op: 89 p1: 0 l1: 0 p2: 0 l2: 0.
    e < 0 ifTrue: [Lisp at: ''stjit-asm-refused'' put: (Lisp at: ''stjit-asm-refused'') + 1].
    ^e
  ]
  "épique #437, étape 3 : la version qu''on lie porte dans sa table des points (DeoptMap, cinquième
   champ) la SsaMethod dont elle est l''abaissement (octets de l''IR vérifiée et placement). Elle est
   traduite ici en code de la VM, par la primitive de liaison (miroir racine : la même confiance que
   Lisp evaluate:), et devient la traduction de la version ; une SsaMethod refusée (forme, indices)
   laisse la traduction ordinaire des octets. Rien d''autre ne lit ce champ : une méthode quelconque
   qui porterait une telle table n''y gagne rien"
  SysRtJit class >> optVmText: opt [
    <lisp: ''opt-vm-text!''>
    <arg: #opt type: ''Oop''>
    | lits mp e |
    (Lisp at: ''stjit-threshold'') = 0 ifTrue: [^0].
    lits := self methLits: opt.
    (lits = (Lisp at: ''st-nil'') or: [(self oopSize: lits) = 0]) ifTrue: [^0].
    mp := self oopAt: lits i: (self oopSize: lits) - 1.
    "(opt-map-class est la classe du dernier littéral de la première version liée, qui peut être un
     tremplin : un objet d''octets, un symbole ; seule une table de pointeurs à cinq champs est lue)"
    ((self isPtr: mp) and: [((self oopClass: mp) = (Lisp at: ''opt-map-class'')) and: [(((Memory at: mp + 16) bitAnd: 3) = 0) and: [(self oopSize: mp) = 5]]]) not ifTrue: [^0].
    e := self ssaTranslate: (self oopAt: mp i: 4) opt: opt.
    e < 0 ifTrue: [^0].
    Lisp at: ''stjit-compiled'' put: (Lisp at: ''stjit-compiled'') + 1.
    self oopAtPut: opt i: self mJit v: (self stInt: -2 - e).
    ^e
  ]
  SysRtJit class >> opHJitRun: fn [
    <lisp: ''op-h-jit-run''>
    ^fn value
  ]
  "(après une sortie qui rend 0, une instruction est faite par l''interpréteur, puis la traduction est
    réarmée si le contexte est le même, sans collecte, et seulement si ip-jit est encore la traduction de
    sa méthode : une primitive qui fait tourner du code jusqu''au bout (st-run-method) rend le contexte par
    ctx-load! ; si sa version a été défaite entre-temps (optimiseur, priorité 7), ctx-load! pose le piège
    des versions défaites sans toucher ip-jit, qui désigne la traduction d''une autre méthode : la réarmer
    faisait tourner cette traduction sur ce contexte)"
  SysRtJit class >> opHJit [
    <lisp: ''op-h-jit''>
    | c moves fn |
    Lisp at: ''ip-pc'' put: (Lisp at: ''ip-pc'') - 1.
    (self opHJitRun: (Lisp at: ''ip-jit'')) = 0 ifTrue: [c := (Lisp at: ''ip-ctx'') as: ''Word''. moves := (Lisp at: ''gc-moves''). Lisp at: ''ip-code'' put: (self oopAt: (self oopAt: (Lisp at: ''ip-ctx'') i: self cMethod) i: self mCode) + 24. fn := Memory at: (Lisp at: ''op-table'') + ((Lisp call: ''fetch!'') * 8). fn value. ((Lisp at: ''gc-moves'') = moves and: [((Lisp at: ''ip-ctx'') as: ''Word'') = c and: [(self oopAt: (self oopAt: (Lisp at: ''ip-ctx'') i: self cMethod) i: self mJit) = (self stInt: -2 - (Lisp at: ''ip-jit''))]]) ifTrue: [Lisp at: ''ip-code'' put: (Lisp at: ''stjit-trap''). ^0]. ^0].
    ^0
  ]

]' ]
  "15-gc.lisp : ramasse-miettes (eden et survivants copiés, ancien tas marqué et balayé par étapes, cartes, segment commun, compactage) ; étape 8 (#308), en dernier ; le module est typé en mots : le collecteur manipule des adresses que lui-même déplace, comme le lint du Lisp l'exemptait (déclarations de 15-gc) ; les petites fonctions que le Lisp inline (barrière, wb!, gc-check!) restent en Lisp"
  SysRuntime class >> gcSource [ ^'SysModule subclass: SysRtGc [
  SysRtGc class >> rootAdd: o [
    <lisp: ''root-add!''>
    ^SysRtBase vecPush: (Lisp at: ''st-roots'') x: o
  ]
  SysRtGc class >> rootGet: i [
    <lisp: ''root-get''>
    ^SysRtBase vecGet: (Lisp at: ''st-roots'') i: i
  ]
  SysRtGc class >> rootPop [
    <lisp: ''root-pop!''>
    ^SysRtBase vecPop: (Lisp at: ''st-roots'')
  ]
  SysRtGc class >> copyWords: dst src: src n: n [
    <lisp: ''copy-words''>
    n > 0 ifTrue: [^Memory copyTo: dst from: src count: 8 * n].
    ^0
  ]
  SysRtGc class >> fwdChase: v [
    <lisp: ''fwd-chase''>
    | v2 |
    v2 := v.
    [self isFwdReplaced: v2] whileTrue: [v2 := Memory at: v2].
    ^v2
  ]
  SysRtGc class >> isFwdSame: a b: b [
    <lisp: ''fwd-same?''>
    ^(self fwdChase: a) = (self fwdChase: b)
  ]
  SysRtGc class >> gcShadeAt: o p: p v: v [
    <lisp: ''gc-shade-at!''>
    | x |
    ((Lisp at: ''fwd-live'') and: [(self isPtr: v) and: [(v >= (Lisp at: ''sth-base'')) and: [(v < (Lisp at: ''sth-end'')) and: [(Memory at: v + 16) bitAnd: self metaReplaced]]]]) ifTrue: [x := self fwdChase: v. Memory at: p put: x. ^Lisp call: ''wb-at!'' with: o with: p with: x].
    ^self gcShade: v
  ]
  SysRtGc class >> markReplaced: old new: new [
    <lisp: ''mark-replaced!''>
    Lisp call: ''opt-replaced!'' with: old.
    Memory at: old + 16 put: ((Memory at: old + 16) bitOr: self metaReplaced).
    Memory at: old put: new.
    ^Lisp call: ''wb!'' with: old with: new
  ]
  SysRtGc class >> allocTotal [
    <lisp: ''alloc-total''>
    ^(Lisp at: ''gc-alloc-acc'') + ((Lisp at: ''om-free'') - (Lisp at: ''eden-base''))
  ]
  SysRtGc class >> flBin: w [
    <lisp: ''fl-bin''>
    | k x |
    k := 0.
    x := w.
    [x > 1] whileTrue: [x := x >> 1. k := k + 1].
    ^self min: k b: self flNbins - 1
  ]
  SysRtGc class >> flHead: k [
    <lisp: ''fl-head''>
    ^Memory at: (Lisp at: ''fl-bins'') + (8 * k)
  ]
  SysRtGc class >> flSetHead: k v: v [
    <lisp: ''fl-set-head!''>
    ^Memory at: (Lisp at: ''fl-bins'') + (8 * k) put: v
  ]
  SysRtGc class >> flClear [
    <lisp: ''fl-clear!''>
    | k |
    k := 0.
    [k < self flNbins] whileTrue: [self flSetHead: k v: 0. k := k + 1].
    Lisp at: ''fl-total'' put: 0
  ]
  SysRtGc class >> flFree: p n: n [
    <lisp: ''fl-free!''>
    | w k |
    n >= 24 ifTrue: [w := n quo: 8. Memory at: p + 8 put: 0. Memory at: p + 16 put: (((w - 3) << 8) bitOr: self fmtFree). k := self flBin: w. Memory at: p put: (self flHead: k). self flSetHead: k v: p. Lisp at: ''fl-total'' put: (Lisp at: ''fl-total'') + n. ^0].
    n > 0 ifTrue: [Memory at: p put: 1. n = 16 ifTrue: [^Memory at: p + 8 put: 1]. ^0].
    ^0
  ]
  SysRtGc class >> flFormat: p n: n [
    <lisp: ''fl-format!''>
    n >= 24 ifTrue: [Memory at: p put: 0. Memory at: p + 8 put: 0. ^Memory at: p + 16 put: ((((n quo: 8) - 3) << 8) bitOr: self fmtFree)].
    n > 0 ifTrue: [Memory at: p put: 1. n = 16 ifTrue: [^Memory at: p + 8 put: 1]. ^0].
    ^0
  ]
  SysRtGc class >> flTake: n [
    <lisp: ''fl-take!''>
    | k r prev b |
    k := self flBin: (n quo: 8).
    r := 0.
    [r = 0 and: [k < self flNbins]] whileTrue: [prev := 0. b := self flHead: k. [b ~= 0 and: [r = 0]] whileTrue: [(8 * (3 + (self oopSize: b))) >= n ifTrue: [prev ifTrue: [Memory at: prev put: (Memory at: b)] ifFalse: [self flSetHead: k v: (Memory at: b)]. r := b] ifFalse: [prev := b. b := Memory at: b]]. k := k + 1].
    r ifTrue: [Lisp at: ''fl-total'' put: (Lisp at: ''fl-total'') - (8 * (3 + (self oopSize: r)))].
    ^r
  ]
  SysRtGc class >> flLargest [
    <lisp: ''fl-largest''>
    | k r b |
    k := self flNbins - 1.
    r := (Lisp at: ''ol-limit'') - (Lisp at: ''ol-free'').
    [k >= 0 and: [(self flHead: k) = 0]] whileTrue: [k := k - 1].
    k >= 0 ifTrue: [b := self flHead: k. [b] whileTrue: [r := self max: r b: 8 * (3 + (self oopSize: b)). b := Memory at: b]].
    ^r
  ]
  SysRtGc class >> oldFreeBytes [
    <lisp: ''old-free-bytes''>
    ^(Lisp at: ''fl-total'') + ((Lisp at: ''ol-limit'') - (Lisp at: ''ol-free''))
  ]
  SysRtGc class >> gcFreeBytes [
    <lisp: ''gc-free-bytes''>
    ^(self oldFreeBytes) + ((Lisp at: ''om-limit'') - (Lisp at: ''om-free''))
  ]
  SysRtGc class >> oldRetire [
    <lisp: ''old-retire!''>
    ((Lisp at: ''gc-phase'') = 2 and: [(Lisp at: ''ol-free'') >= (Lisp at: ''sw-pos'')]) ifTrue: [self flFormat: (Lisp at: ''ol-free'') n: (Lisp at: ''ol-limit'') - (Lisp at: ''ol-free'')] ifFalse: [self flFree: (Lisp at: ''ol-free'') n: (Lisp at: ''ol-limit'') - (Lisp at: ''ol-free'')].
    Lisp at: ''ol-free'' put: 0.
    Lisp at: ''ol-limit'' put: 0
  ]
  SysRtGc class >> oldRefill: n [
    <lisp: ''old-refill!''>
    | b |
    self oldRetire.
    b := self flTake: (self max: n b: self regionMin).
    b = 0 ifTrue: [b := self flTake: n].
    b = 0 ifTrue: [^0].
    Lisp at: ''ol-free'' put: b.
    Lisp at: ''ol-limit'' put: b + (8 * (3 + (self oopSize: b))).
    ^1
  ]
  SysRtGc class >> oldGrowFor: n [
    <lisp: ''old-grow-for!''>
    ((self heapGrow: (self max: n b: (((Lisp at: ''sth-end'') - (Lisp at: ''sth-base'')) quo: 4))) and: [self oldRefill: n]) ifTrue: [^1].
    ((self lowSpaceSpareTake) and: [(self heapGrow: n) and: [self oldRefill: n]]) ifTrue: [^1].
    ^0
  ]
  SysRtGc class >> oldAllocRaw: n [
    <lisp: ''old-alloc-raw''>
    | o |
    (((Lisp at: ''ol-free'') + n) > (Lisp at: ''ol-limit'') and: [((self oldRefill: n) = 0) and: [((Lisp at: ''gc-phase'') ~= 2 or: [self gcSweepStep: (Lisp at: ''sth-end''). (self oldRefill: n) = 0]) and: [(self oldGrowFor: n) = 0]]]) ifTrue: [^0].
    o := (Lisp at: ''ol-free'').
    Lisp at: ''ol-free'' put: o + n.
    Lisp at: ''gc-old-alloc'' put: (Lisp at: ''gc-old-alloc'') + n.
    ^o
  ]
  SysRtGc class >> gcColorNew: o [
    <lisp: ''gc-color-new!''>
    (Lisp at: ''gc-phase'') ifTrue: [(Lisp at: ''gc-phase'') = 1 ifTrue: [((Memory at: o + 16) bitAnd: self metaMark) not ifTrue: [Memory at: o + 16 put: ((Memory at: o + 16) bitOr: self metaMark). ^SysRtBase vecPush: (Lisp at: ''gc-stack'') x: o]. ^0]. o >= (Lisp at: ''sw-pos'') ifTrue: [^Memory at: o + 16 put: ((Memory at: o + 16) bitOr: self metaMark)]. ^0].
    ^0
  ]
  SysRtGc class >> gcShade: v [
    <lisp: ''gc-shade!''>
    | m |
    ((self isPtr: v) and: [(v >= (Lisp at: ''perm-hi'')) and: [(v >= (Lisp at: ''sth-base'')) and: [v < (Lisp at: ''sth-end'')]]]) ifTrue: [m := Memory at: v + 16. (m bitAnd: self metaMark) not ifTrue: [Memory at: v + 16 put: (m bitOr: self metaMark). ^SysRtBase vecPush: (Lisp at: ''gc-stack'') x: v]. ^0].
    ^0
  ]
  SysRtGc class >> gcRegray: o [
    <lisp: ''gc-regray!''>
    (o < (Lisp at: ''perm-hi'') and: [o >= (Lisp at: ''sth-base'')]) ifTrue: [self permDirty: o. (Lisp at: ''gc-marking'') ifTrue: [^SysRtBase vecPush: (Lisp at: ''gc-stack'') x: o]. ^0].
    ((Lisp at: ''gc-marking'') and: [(o >= (Lisp at: ''sth-base'')) and: [o < (Lisp at: ''sth-end'')]]) ifTrue: [Memory at: o + 16 put: ((Memory at: o + 16) bitOr: self metaMark). ^SysRtBase vecPush: (Lisp at: ''gc-stack'') x: o].
    ^0
  ]
  SysRtGc class >> oldAlloc: n [
    <lisp: ''old-alloc''>
    ^self oldAllocRaw: n
  ]
  SysRtGc class >> permDirty: o [
    <lisp: ''perm-dirty!''>
    ^Memory u8At: (Lisp at: ''perm-cards'') + ((o - (Lisp at: ''sth-base'')) >> 9) put: 1
  ]
  SysRtGc class >> permNote: o v: v [
    <lisp: ''perm-note!''>
    o >= (Lisp at: ''sth-base'') ifTrue: [v >= (Lisp at: ''perm-hi'') ifTrue: [(self isPtr: v) ifTrue: [^self permDirty: o]. ^0]. ^0].
    ^0
  ]
  SysRtGc class >> permOff [
    <lisp: ''perm-off!''>
    Lisp at: ''perm-hi'' put: 0.
    Lisp at: ''gc-perm-pos'' put: -1
  ]
  SysRtGc class >> isPermEscapes: o [
    <lisp: ''perm-escapes?''>
    | i n c r v |
    ^(Memory u8At: (Lisp at: ''perm-cards'') + ((o - (Lisp at: ''sth-base'')) >> 9)) = 0 and: [i := 0. n := (self oopFmt: o) = self fmtPtr ifTrue: [self oopSize: o] ifFalse: [0]. c := Memory at: o. r := 0. ((self isPtr: c) and: [c >= (Lisp at: ''perm-hi'')]) ifTrue: [r := 1]. [r not and: [i < n]] whileTrue: [v := self oopAt: o i: i. ((self isPtr: v) and: [v >= (Lisp at: ''perm-hi'')]) ifTrue: [r := 1]. i := i + 1]. r]
  ]
  SysRtGc class >> isGcMarked: o [
    <lisp: ''gc-marked?''>
    ^o < (Lisp at: ''perm-hi'') or: [(Memory at: o + 16) bitAnd: self metaMark]
  ]
  SysRtGc class >> gcPermStep: n [
    <lisp: ''gc-perm-step!''>
    | c e k o ce |
    (Lisp at: ''gc-perm-pos'') < 0 ifTrue: [^0].
    c := (Lisp at: ''gc-perm-pos'').
    e := self min: (Lisp at: ''perm-ncards'') b: (Lisp at: ''gc-perm-pos'') + n.
    k := 0.
    [c < e] whileTrue: [(Memory u8At: (Lisp at: ''perm-cards'') + c) ~= 0 ifTrue: [o := Memory at: (Lisp at: ''perm-first'') + (8 * c). ce := (Lisp at: ''sth-base'') + ((c + 1) << 9). [o ~= 0 and: [(o < ce) and: [o < (Lisp at: ''perm-hi'')]]] whileTrue: [k := k + (self gcMarkFields: o). o := self heapNext: o]]. c := c + 1].
    k := (k + 1) + ((e - (Lisp at: ''gc-perm-pos'')) quo: 64).
    Lisp at: ''gc-perm-pos'' put: (e >= (Lisp at: ''perm-ncards'') ifTrue: [-1] ifFalse: [e]).
    ^k
  ]
  SysRtGc class >> permFixReplaced [
    <lisp: ''perm-fix-replaced!''>
    | c o ce |
    c := 0.
    [c < (Lisp at: ''perm-ncards'')] whileTrue: [o := Memory at: (Lisp at: ''perm-first'') + (8 * c). ce := (Lisp at: ''sth-base'') + ((c + 1) << 9). [o ~= 0 and: [(o < ce) and: [o < (Lisp at: ''perm-hi'')]]] whileTrue: [((Memory at: o + 16) bitAnd: self metaReplaced) not ifTrue: [self permFixObject: o]. o := self heapNext: o]. c := c + 1]
  ]
  SysRtGc class >> permFixObject: o [
    <lisp: ''perm-fix-object!''>
    | k k2 i n v |
    k := Memory at: o.
    k2 := self fwdChase: k.
    k2 ~= k ifTrue: [Memory at: o put: k2. Lisp call: ''wb!'' with: o with: k2].
    (self oopFmt: o) = self fmtPtr ifTrue: [i := 0. n := self oopSize: o. [i < n] whileTrue: [v := self oopAt: o i: i. (self isFwdReplaced: v) ifTrue: [self oopAtPut: o i: i v: (self fwdChase: v)]. i := i + 1]. ^0].
    ^0
  ]
  SysRtGc class >> gcShare [
    <lisp: ''gc-share!''>
    | n o a |
    self gcCompact.
    n := 1 + (((Lisp at: ''ol-free'') - (Lisp at: ''sth-base'')) >> 9).
    Lisp at: ''perm-cards'' put: (SysRtBase xmalloc: n).
    Lisp at: ''perm-first'' put: (SysRtBase xmalloc: 8 * n).
    o := (Lisp at: ''sth-base'').
    [o < (Lisp at: ''ol-free'')] whileTrue: [a := (Lisp at: ''perm-first'') + (8 * ((o - (Lisp at: ''sth-base'')) >> 9)). (Memory at: a) = 0 ifTrue: [Memory at: a put: o]. (self isGcCtx: o) ifTrue: [Memory u8At: (Lisp at: ''perm-cards'') + ((o - (Lisp at: ''sth-base'')) >> 9) put: 1]. o := self heapNext: o].
    Lisp at: ''perm-ncards'' put: n.
    Lisp at: ''perm-hi'' put: (Lisp at: ''ol-free'')
  ]
  SysRtGc class >> remember: o [
    <lisp: ''remember!''>
    self rsAdd: o.
    (self isCtBig: o) ifTrue: [^self ctMarkRange: o + 24 n: 8 * (self oopSize: o)].
    ^0
  ]
  SysRtGc class >> rememberAt: o p: p [
    <lisp: ''remember-at!''>
    Memory u8At: (Lisp at: ''ct-base'') + ((p - (Lisp at: ''sth-base'')) >> 9) put: 1.
    ^self rsAdd: o
  ]
  SysRtGc class >> isCtBig: o [
    <lisp: ''ct-big?''>
    ^(self oopFmt: o) = self fmtPtr and: [((self oopSize: o) >= self ctMin) and: [(self isGcCtx: o) not]]
  ]
  SysRtGc class >> ctMarkRange: p n: n [
    <lisp: ''ct-mark-range!''>
    | c ce |
    n > 0 ifTrue: [c := (p - (Lisp at: ''sth-base'')) >> 9. ce := (((p + n) + -1) - (Lisp at: ''sth-base'')) >> 9. [c <= ce] whileTrue: [Memory u8At: (Lisp at: ''ct-base'') + c put: 1. c := c + 1]. ^0].
    ^0
  ]
  SysRtGc class >> rememberRange: o p: p n: n [
    <lisp: ''remember-range!''>
    self ctMarkRange: p n: n.
    ^self rsAdd: o
  ]
  SysRtGc class >> rsAdd: o [
    <lisp: ''rs-add!''>
    | k p m |
    k := (o - (Lisp at: ''sth-base'')) >> 3.
    p := (Lisp at: ''rs-bits'') + (k >> 3).
    m := 1 << (k bitAnd: 7).
    ((Memory u8At: p) bitAnd: m) = 0 ifTrue: [Memory u8At: p put: ((Memory u8At: p) bitOr: m). (Lisp at: ''rs-len'') < (Lisp at: ''rs-cap'') ifTrue: [Memory at: (Lisp at: ''rs-data'') + (8 * (Lisp at: ''rs-len'')) put: o. Lisp at: ''rs-len'' put: (Lisp at: ''rs-len'') + 1. ^0]. Lisp at: ''rs-overflow'' put: 1. ^0].
    ^0
  ]
  SysRtGc class >> isRemembered: o [
    <lisp: ''remembered?''>
    | k |
    k := (o - (Lisp at: ''sth-base'')) >> 3.
    ^((Memory u8At: (Lisp at: ''rs-bits'') + (k >> 3)) bitAnd: (1 << (k bitAnd: 7))) ~= 0
  ]
  SysRtGc class >> forget: o [
    <lisp: ''forget!''>
    | k p |
    k := (o - (Lisp at: ''sth-base'')) >> 3.
    p := (Lisp at: ''rs-bits'') + (k >> 3).
    ^Memory u8At: p put: ((Memory u8At: p) bitAnd: (255 bitXor: (1 << (k bitAnd: 7))))
  ]
  SysRtGc class >> rsAt: i [
    <lisp: ''rs-at''>
    ^Memory at: (Lisp at: ''rs-data'') + (8 * i)
  ]
  SysRtGc class >> rsClearBits [
    <lisp: ''rs-clear-bits!''>
    Memory fill: (Lisp at: ''rs-bits'') words: ((((Lisp at: ''sth-end'') - (Lisp at: ''sth-base'')) >> 6) + 7) >> 3 with: 0.
    ^Memory fill: (Lisp at: ''ct-base'') words: (Lisp at: ''ct-len'') >> 3 with: 0
  ]
  SysRtGc class >> isGcCtx: o [
    <lisp: ''gc-ctx?''>
    ^(Memory at: o) = (Lisp at: ''cls-context'')
  ]
  SysRtGc class >> isBy: v [
    <lisp: ''by?''>
    ^(self isPtr: v) and: [(v >= (Lisp at: ''sth-base'')) and: [(v < (Lisp at: ''sth-end'')) and: [((Memory at: v + 16) bitAnd: self metaEscaped) and: [((Memory at: v) ~= (Lisp at: ''cls-context'')) and: [(Memory at: v) ~= (Lisp at: ''cls-method'')]]]]]
  ]
  SysRtGc class >> byNew: o total: total [
    <lisp: ''by-new!''>
    ((Lisp at: ''gc-phase'') = 0 and: [((Memory at: o) ~= (Lisp at: ''cls-context'')) and: [(Memory at: o) ~= (Lisp at: ''cls-method'')]]) ifTrue: [(Lisp at: ''by-vec'') = 0 ifTrue: [Lisp at: ''by-vec'' put: (SysRtBase vecNew)]. Memory at: o + 16 put: ((Memory at: o + 16) bitOr: self metaEscaped). SysRtBase vecPush: (Lisp at: ''by-vec'') x: o. Lisp at: ''by-n'' put: (Lisp at: ''by-n'') + 1. Lisp at: ''by-bytes'' put: (Lisp at: ''by-bytes'') + total. ^0].
    ^0
  ]
  SysRtGc class >> byKeep: v [
    <lisp: ''by-keep!''>
    Memory at: v + 16 put: ((Memory at: v + 16) bitAnd: (-1 bitXor: self metaEscaped)).
    (Lisp at: ''by-kept'') = 0 ifTrue: [Lisp at: ''by-kept'' put: (SysRtBase vecNew)].
    ^SysRtBase vecPush: (Lisp at: ''by-kept'') x: v
  ]
  SysRtGc class >> byScanKept [
    <lisp: ''by-scan-kept!''>
    | p |
    [(Memory at: (Lisp at: ''by-kept'') + 8) > 0] whileTrue: [p := SysRtBase vecPop: (Lisp at: ''by-kept''). (self isCtBig: p) ifTrue: [self mnScanCards: p] ifFalse: [self mnScan: p]. (Lisp at: ''mn-young'') ifTrue: [self remember: p]]
  ]
  SysRtGc class >> bySettle [
    <lisp: ''by-settle!''>
    | i n v |
    (Lisp at: ''by-n'') ifTrue: [i := 0. n := Memory at: (Lisp at: ''by-vec'') + 8. [i < n] whileTrue: [v := SysRtBase vecGet: (Lisp at: ''by-vec'') i: i. (self isBy: v) ifTrue: [Memory at: v + 16 put: ((Memory at: v + 16) bitAnd: (-1 bitXor: self metaEscaped))]. i := i + 1]. ^self byReset].
    ^0
  ]
  SysRtGc class >> byReset [
    <lisp: ''by-reset!''>
    Memory at: (Lisp at: ''by-vec'') + 8 put: 0.
    Lisp at: ''by-n'' put: 0.
    Lisp at: ''by-bytes'' put: 0
  ]
  SysRtGc class >> bySweep [
    <lisp: ''by-sweep!''>
    | i n f0 total v size |
    (Lisp at: ''by-n'') ifTrue: [i := 0. n := Memory at: (Lisp at: ''by-vec'') + 8. f0 := (Lisp at: ''by-freed''). total := (Lisp at: ''by-bytes''). [i < n] whileTrue: [v := SysRtBase vecGet: (Lisp at: ''by-vec'') i: i. (self isBy: v) ifTrue: [size := 8 * (3 + (Lisp call: ''data-words'' with: (self oopFmt: v) with: (self oopSize: v))). self forget: v. Lisp at: ''by-freed'' put: (Lisp at: ''by-freed'') + size. self flFree: v n: size]. i := i + 1]. Lisp at: ''by-threshold'' put: ((2 * ((Lisp at: ''by-freed'') - f0)) < total ifTrue: [self min: (((Lisp at: ''sth-end'') - (Lisp at: ''sth-base'')) quo: 4) b: 2 * (self max: (Lisp at: ''by-threshold'') b: (Lisp at: ''eden-end'') - (Lisp at: ''eden-base''))] ifFalse: [(Lisp at: ''eden-end'') - (Lisp at: ''eden-base'')]). ^self byReset].
    ^0
  ]
  SysRtGc class >> ctxTouch: c [
    <lisp: ''ctx-touch!''>
    c < (Lisp at: ''sth-end'') ifTrue: [c >= (Lisp at: ''sth-base'') ifTrue: [^self rsAdd: c]. ^0].
    ^0
  ]
  SysRtGc class >> isGcCtxKeep: o [
    <lisp: ''gc-ctx-keep?''>
    ^(self isGcCtx: o) and: [(Lisp at: ''gc-marking'') or: [o = ((Lisp at: ''ip-ctx'') as: ''Word'')]]
  ]
  SysRtGc class >> ctxOldAdd: c [
    <lisp: ''ctx-old-add!''>
    (Lisp at: ''ctx-old'') = 0 ifTrue: [Lisp at: ''ctx-old'' put: (SysRtBase vecNew)].
    ^SysRtBase vecPush: (Lisp at: ''ctx-old'') x: c
  ]
  SysRtGc class >> ctxOldRebuild [
    <lisp: ''ctx-old-rebuild!''>
    | o |
    (Lisp at: ''ctx-old'') ifTrue: [Memory at: (Lisp at: ''ctx-old'') + 8 put: 0].
    o := self oldSkip: (Lisp at: ''sth-base'').
    [o] whileTrue: [(self isGcCtx: o) ifTrue: [self ctxOldAdd: o]. o := self oldSkip: (self heapNext: o)]
  ]
  SysRtGc class >> ctxOldKeepMarked [
    <lisp: ''ctx-old-keep-marked!''>
    | i j n c |
    (Lisp at: ''ctx-old'') ifTrue: [i := 0. j := 0. n := Memory at: (Lisp at: ''ctx-old'') + 8. [i < n] whileTrue: [c := SysRtBase vecGet: (Lisp at: ''ctx-old'') i: i. (self isGcMarked: c) ifTrue: [SysRtBase vecSet: (Lisp at: ''ctx-old'') i: j x: c. j := j + 1]. i := i + 1]. ^Memory at: (Lisp at: ''ctx-old'') + 8 put: j].
    ^0
  ]
  SysRtGc class >> ctxOldRemember [
    <lisp: ''ctx-old-remember!''>
    | i n |
    (Lisp at: ''ctx-old'') ifTrue: [i := 0. n := Memory at: (Lisp at: ''ctx-old'') + 8. [i < n] whileTrue: [self rsAdd: (SysRtBase vecGet: (Lisp at: ''ctx-old'') i: i). i := i + 1]. ^0].
    ^0
  ]
  SysRtGc class >> heapSetup: base size: size top: top [
    <lisp: ''heap-setup!''>
    | p bits |
    self permOff.
    Lisp at: ''sth-base'' put: base.
    Lisp at: ''sth-max'' put: base + size.
    Lisp at: ''sth-end'' put: (((Lisp at: ''gc-heap-initial'') > 0 and: [(Lisp at: ''gc-heap-initial'') < size]) ifTrue: [self max: base + (8 * ((Lisp at: ''gc-heap-initial'') quo: 8)) b: top] ifFalse: [(Lisp at: ''sth-max'')]).
    Lisp at: ''fl-bins'' put: (Lisp at: ''om-other'').
    self flClear.
    Lisp at: ''ol-free'' put: top.
    Lisp at: ''ol-limit'' put: (Lisp at: ''sth-end'').
    self gcReserveSetup.
    Lisp at: ''gc-trigger'' put: (((Lisp at: ''sth-end'') - (Lisp at: ''sth-base'')) quo: 2).
    Lisp at: ''gc-phase'' put: 0.
    Lisp at: ''gc-marking'' put: 0.
    p := (Lisp at: ''om-other'') + (8 * self flNbins).
    bits := 8 * (((size >> 6) + 7) >> 3).
    Lisp at: ''rs-bits'' put: p.
    p := p + bits.
    Lisp at: ''rs-data'' put: p.
    Lisp at: ''rs-cap'' put: (self max: 1024 b: size >> 9).
    p := p + (8 * (Lisp at: ''rs-cap'')).
    Lisp at: ''ct-base'' put: p.
    Lisp at: ''ct-len'' put: 8 * (((size >> 9) + 8) >> 3).
    p := p + (Lisp at: ''ct-len'').
    Lisp at: ''rs-len'' put: 0.
    Lisp at: ''rs-overflow'' put: 0.
    self rsClearBits.
    ^self nurserySetup: p
  ]
  SysRtGc class >> gcReserveSetup [
    <lisp: ''gc-reserve-setup!''>
    Lisp at: ''gc-reserve'' put: (self max: 8192 b: (((Lisp at: ''sth-end'') - (Lisp at: ''sth-base'')) quo: 8)).
    Lisp at: ''gc-want'' put: (Lisp at: ''gc-reserve'')
  ]
  SysRtGc class >> nurserySetup: p [
    <lisp: ''nursery-setup!''>
    | h e |
    e := (Lisp at: ''gc-young-size'') > 0 ifTrue: [(Lisp at: ''gc-young-size'')] ifFalse: [h := (Lisp at: ''gc-heap-initial'') > 0 ifTrue: [self min: (Lisp at: ''gc-heap-initial'') b: (Lisp at: ''om-size'')] ifFalse: [(Lisp at: ''om-size'')]. self max: 4096 b: (self min: 2097152 b: (self max: (h quo: 16) b: (self min: (h quo: 2) b: 262144)))].
    e := 8 * ((self min: e b: ((Lisp at: ''om-size'') quo: 2)) quo: 8).
    Lisp at: ''surv-size'' put: 8 * ((self max: 1024 b: (e quo: 8)) quo: 8).
    Lisp at: ''eden-base'' put: p.
    Lisp at: ''eden-end'' put: p + e.
    Lisp at: ''young-max'' put: (e quo: 8).
    Lisp at: ''surv-a'' put: (Lisp at: ''eden-end'').
    Lisp at: ''surv-b'' put: (Lisp at: ''surv-a'') + (Lisp at: ''surv-size'').
    Lisp at: ''nur-lo'' put: (Lisp at: ''eden-base'').
    Lisp at: ''nur-hi'' put: (Lisp at: ''surv-b'') + (Lisp at: ''surv-size'').
    Lisp at: ''surv-from'' put: (Lisp at: ''surv-a'').
    Lisp at: ''surv-free'' put: (Lisp at: ''surv-a'').
    Lisp at: ''om-free'' put: (Lisp at: ''eden-base'').
    Lisp at: ''om-limit'' put: (Lisp at: ''eden-end'').
    ^self gcSetMark
  ]
  SysRtGc class >> gcSetMark [
    <lisp: ''gc-set-mark!''>
    Lisp at: ''om-mark'' put: (Lisp at: ''eden-end'') - (((Lisp at: ''eden-end'') - (Lisp at: ''eden-base'')) quo: 16)
  ]
  SysRtGc class >> gcConfigure: verify young: young step: step [
    <lisp: ''gc-configure!''>
    Lisp at: ''gc-verify'' put: verify.
    step > 0 ifTrue: [Lisp at: ''gc-mark-budget'' put: step. Lisp at: ''gc-sweep-budget'' put: 64 * step. Lisp at: ''gc-eager'' put: 1. Lisp at: ''gc-trigger'' put: (Lisp at: ''sth-end'')].
    (young > 0 and: [young ~= (Lisp at: ''gc-young-size'')]) ifTrue: [self gc. Lisp at: ''gc-young-size'' put: young. ^self nurserySetup: (Lisp at: ''eden-base'')].
    ^0
  ]
  SysRtGc class >> heapNext: o [
    <lisp: ''heap-next''>
    ^o + (8 * (3 + (Lisp call: ''data-words'' with: (self oopFmt: o) with: (self oopSize: o))))
  ]
  SysRtGc class >> oldSkip: o [
    <lisp: ''old-skip''>
    | o2 r |
    o2 := o.
    r := 0.
    [r = 0 and: [o2 < (Lisp at: ''sth-end'')]] whileTrue: [(o2 = (Lisp at: ''ol-free'') and: [(Lisp at: ''ol-free'') < (Lisp at: ''ol-limit'')]) ifTrue: [o2 := (Lisp at: ''ol-limit'')] ifFalse: [(Memory at: o2) = 1 ifTrue: [o2 := o2 + 8] ifFalse: [(self oopFmt: o2) = self fmtFree ifTrue: [o2 := self heapNext: o2] ifFalse: [r := o2]]]].
    ^r
  ]
  SysRtGc class >> survFirst [
    <lisp: ''surv-first''>
    (Lisp at: ''surv-from'') < (Lisp at: ''surv-free'') ifTrue: [^(Lisp at: ''surv-from'')].
    ^0
  ]
  SysRtGc class >> edenFirst [
    <lisp: ''eden-first''>
    (Lisp at: ''eden-base'') < (Lisp at: ''om-free'') ifTrue: [^(Lisp at: ''eden-base'')].
    ^self survFirst
  ]
  SysRtGc class >> heapFirst [
    <lisp: ''heap-first''>
    | r |
    r := self oldSkip: (Lisp at: ''sth-base'').
    r ifTrue: [^r].
    ^self edenFirst
  ]
  SysRtGc class >> heapAfter: o [
    <lisp: ''heap-after''>
    | n r |
    n := self heapNext: o.
    o < (Lisp at: ''sth-end'') ifTrue: [r := self oldSkip: n. r ifTrue: [^r]. ^self edenFirst].
    o < (Lisp at: ''eden-end'') ifTrue: [n < (Lisp at: ''om-free'') ifTrue: [^n]. ^self survFirst].
    n < (Lisp at: ''surv-free'') ifTrue: [^n].
    ^0
  ]
  SysRtGc class >> isHeapContains: p [
    <lisp: ''heap-contains?''>
    ^(p >= (Lisp at: ''sth-base'') and: [p < (Lisp at: ''sth-end'')]) or: [(p >= (Lisp at: ''eden-base'') and: [p < (Lisp at: ''om-free'')]) or: [p >= (Lisp at: ''surv-from'') and: [p < (Lisp at: ''surv-free'')]]]
  ]
  SysRtGc class >> gcFull [
    <lisp: ''gc-full!''>
    ^self gc
  ]
  SysRtGc class >> heapLo [
    <lisp: ''heap-lo''>
    ^(Lisp at: ''sth-base'')
  ]
  SysRtGc class >> heapHi [
    <lisp: ''heap-hi''>
    ^(Lisp at: ''ol-free'')
  ]
  SysRtGc class >> gcImageSkips: b [
    <lisp: ''gc-image-skips!''>
    SysRtBase sbPutc: b c: 32.
    SysRtBase sbInt: b n: (Lisp at: ''nur-lo'').
    SysRtBase sbPutc: b c: 32.
    SysRtBase sbInt: b n: (Lisp at: ''om-other'') + (Lisp at: ''om-size'').
    SysRtBase sbPutc: b c: 32.
    SysRtBase sbInt: b n: (Lisp at: ''ol-free'').
    SysRtBase sbPutc: b c: 32.
    SysRtBase sbInt: b n: (Lisp at: ''ol-limit'').
    ^self heapReservedSkip: b
  ]
  SysRtGc class >> heapReservedSkip: b [
    <lisp: ''heap-reserved-skip!''>
    (Lisp at: ''sth-end'') < (Lisp at: ''sth-max'') ifTrue: [SysRtBase sbPutc: b c: 32. SysRtBase sbInt: b n: (Lisp at: ''sth-end''). SysRtBase sbPutc: b c: 32. ^SysRtBase sbInt: b n: (Lisp at: ''sth-max'')].
    ^0
  ]
  SysRtGc class >> heapGrow: n [
    <lisp: ''heap-grow!''>
    | o ne w r |
    o := (Lisp at: ''sth-end'').
    ne := self min: (Lisp at: ''sth-max'') - (self lowSpaceSpare) b: (Lisp at: ''sth-end'') + (65536 * ((n + 65535) quo: 65536)).
    ne <= o ifTrue: [^0].
    Lisp at: ''sth-end'' put: ne.
    (Lisp at: ''ol-limit'') = o ifTrue: [Lisp at: ''ol-limit'' put: ne] ifFalse: [(Lisp at: ''gc-phase'') = 2 ifTrue: [self flFormat: o n: ne - o] ifFalse: [self flFree: o n: ne - o]].
    Lisp at: ''gc-grows'' put: (Lisp at: ''gc-grows'') + 1.
    w := (Lisp at: ''gc-want'').
    r := (Lisp at: ''gc-reserve'').
    self gcReserveSetup.
    w < r ifTrue: [Lisp at: ''gc-want'' put: w].
    ^1
  ]
  SysRtGc class >> heapGrowToGoal [
    <lisp: ''heap-grow-to-goal!''>
    | goal |
    (Lisp at: ''sth-end'') < (Lisp at: ''sth-max'') ifTrue: [goal := self gcGoalFactor * (((Lisp at: ''sth-end'') - (Lisp at: ''sth-base'')) - (self oldFreeBytes)). goal > ((Lisp at: ''sth-end'') - (Lisp at: ''sth-base'')) ifTrue: [^self heapGrow: goal - ((Lisp at: ''sth-end'') - (Lisp at: ''sth-base''))]. ^0].
    ^0
  ]
  SysRtGc class >> rsRememberContexts [
    <lisp: ''rs-remember-contexts!''>
    self ctxOldRebuild.
    ^self ctxOldRemember
  ]
  SysRtGc class >> mnFwd: v [
    <lisp: ''mn-fwd''>
    ((self isPtr: v) and: [(v >= (Lisp at: ''eden-base'') and: [v < (Lisp at: ''eden-end'')]) or: [v >= (Lisp at: ''surv-from'') and: [v < (Lisp at: ''mn-from-end'')]]]) ifTrue: [^self mnCopy: v].
    ((Lisp at: ''mn-fix'') and: [(self isPtr: v) and: [(v >= (Lisp at: ''sth-base'')) and: [(v < (Lisp at: ''sth-end'')) and: [(Memory at: v + 16) bitAnd: self metaReplaced]]]]) ifTrue: [^self mnFwd: (Memory at: v)].
    (Lisp at: ''by-n'') ifTrue: [(self isBy: v) ifTrue: [self byKeep: v]].
    ^v
  ]
  SysRtGc class >> mnCopy: o [
    <lisp: ''mn-copy''>
    | meta size new |
    meta := Memory at: o + 16.
    (meta bitAnd: self metaMark) ifTrue: [^Memory at: o].
    (meta bitAnd: self metaReplaced) ifTrue: [^self mnFwd: (Memory at: o)].
    size := 8 * (3 + (Lisp call: ''data-words'' with: (meta bitAnd: 3) with: meta >> 8)).
    new := 0.
    ((Lisp at: ''mn-tenure'') not and: [(o < (Lisp at: ''eden-end'')) and: [((Lisp at: ''mn-to-free'') + size) <= (Lisp at: ''mn-to-end'')]]) ifTrue: [new := (Lisp at: ''mn-to-free''). Lisp at: ''mn-to-free'' put: (Lisp at: ''mn-to-free'') + size] ifFalse: [new := self oldAllocRaw: size. (new = 0 and: [((Lisp at: ''mn-tenure'') ~= 1) and: [((Lisp at: ''mn-to-free'') + size) <= (Lisp at: ''mn-to-end'')]]) ifTrue: [new := (Lisp at: ''mn-to-free''). Lisp at: ''mn-to-free'' put: (Lisp at: ''mn-to-free'') + size] ifFalse: [new = 0 ifTrue: [self gcHeapFull]. new ifTrue: [SysRtBase vecPush: (Lisp at: ''mn-promoted'') x: new. Lisp at: ''gc-promoted-total'' put: (Lisp at: ''gc-promoted-total'') + size]]].
    new = 0 ifTrue: [^o].
    Memory copyTo: new from: o count: size.
    Lisp call: ''probe-gc-move!'' with: new with: o.
    Memory at: o + 16 put: (meta bitOr: self metaMark).
    Memory at: o put: new.
    new < (Lisp at: ''nur-lo'') ifTrue: [self gcColorNew: new].
    Lisp at: ''mn-moved'' put: (Lisp at: ''mn-moved'') + size.
    ^new
  ]
  SysRtGc class >> gcHeapFull [
    <lisp: ''gc-heap-full!''>
    Lisp call: ''st-puts'' with: ''GC : tas plein (phase ''.
    Lisp call: ''put-int'' with: (Lisp at: ''gc-phase'').
    Lisp call: ''st-puts'' with: '', listes ''.
    Lisp call: ''put-int'' with: (Lisp at: ''fl-total'').
    Lisp call: ''st-puts'' with: '', plus grand bloc ''.
    Lisp call: ''put-int'' with: (self flLargest).
    Lisp call: ''st-puts'' with: '', zone ''.
    Lisp call: ''put-int'' with: (Lisp at: ''ol-limit'') - (Lisp at: ''ol-free'').
    Lisp call: ''st-puts'' with: '', tas ''.
    Lisp call: ''put-int'' with: (Lisp at: ''sth-end'') - (Lisp at: ''sth-base'').
    Lisp call: ''st-puts'' with: '')''.
    Sys putChar: 10.
    Sys trap: 2
  ]
  SysRtGc class >> mnScan: o [
    <lisp: ''mn-scan!''>
    | c c2 i n v v2 |
    Lisp at: ''mn-young'' put: 0.
    c := Memory at: o.
    c2 := self mnFwd: c.
    c2 ~= c ifTrue: [Memory at: o put: c2. o < (Lisp at: ''perm-hi'') ifTrue: [self permDirty: o]].
    (self isYoung: c2) ifTrue: [Lisp at: ''mn-young'' put: 1].
    (self oopFmt: o) = self fmtPtr ifTrue: [i := 0. n := self oopSize: o. [i < n] whileTrue: [v := self oopAt: o i: i. (self isPtr: v) ifTrue: [v2 := self mnFwd: v. v2 ~= v ifTrue: [Memory at: o + ((i + 3) * 8) put: v2. o < (Lisp at: ''perm-hi'') ifTrue: [self permDirty: o]]. (v2 >= (Lisp at: ''nur-lo'') and: [v2 < (Lisp at: ''nur-hi'')]) ifTrue: [Lisp at: ''mn-young'' put: 1]]. i := i + 1]. ^0].
    ^0
  ]
  SysRtGc class >> mnScanCards: o [
    <lisp: ''mn-scan-cards!''>
    | c c2 lo hi c3 ce cs y a b v v2 |
    Lisp at: ''mn-young'' put: 0.
    c := Memory at: o.
    c2 := self mnFwd: c.
    c2 ~= c ifTrue: [Memory at: o put: c2. o < (Lisp at: ''perm-hi'') ifTrue: [self permDirty: o]].
    (self isYoung: c2) ifTrue: [Lisp at: ''mn-young'' put: 1].
    lo := o + 24.
    hi := (o + 24) + (8 * (self oopSize: o)).
    c3 := (lo - (Lisp at: ''sth-base'')) >> 9.
    ce := ((hi - 1) - (Lisp at: ''sth-base'')) >> 9.
    [c3 <= ce] whileTrue: [((c3 bitAnd: 7) = 0 and: [((c3 + 8) <= ce) and: [(Memory at: (Lisp at: ''ct-base'') + c3) = 0]]) ifTrue: [c3 := c3 + 8] ifFalse: [(Memory u8At: (Lisp at: ''ct-base'') + c3) ifTrue: [cs := (Lisp at: ''sth-base'') + (c3 << 9). y := 0. a := self max: lo b: cs. b := self min: hi b: cs + 512. [a < b] whileTrue: [v := Memory at: a. (self isPtr: v) ifTrue: [v2 := self mnFwd: v. v2 ~= v ifTrue: [Memory at: a put: v2. o < (Lisp at: ''perm-hi'') ifTrue: [self permDirty: o]]. (v2 >= (Lisp at: ''nur-lo'') and: [v2 < (Lisp at: ''nur-hi'')]) ifTrue: [y := 1]]. a := a + 8]. y ifTrue: [Lisp at: ''mn-young'' put: 1] ifFalse: [(cs >= lo and: [(cs + 512) <= hi]) ifTrue: [Memory u8At: (Lisp at: ''ct-base'') + c3 put: 0]]]. c3 := c3 + 1]]
  ]
  SysRtGc class >> isGcHasYoungAny: o [
    <lisp: ''gc-has-young-any?''>
    | r lo hi c ce cs a b |
    (self isCtBig: o) ifTrue: [r := self isYoung: (Memory at: o). lo := o + 24. hi := (o + 24) + (8 * (self oopSize: o)). c := (lo - (Lisp at: ''sth-base'')) >> 9. ce := ((hi - 1) - (Lisp at: ''sth-base'')) >> 9. [r not and: [c <= ce]] whileTrue: [(Memory u8At: (Lisp at: ''ct-base'') + c) ifTrue: [cs := (Lisp at: ''sth-base'') + (c << 9). a := self max: lo b: cs. b := self min: hi b: cs + 512. [r not and: [a < b]] whileTrue: [(self isYoung: (Memory at: a)) ifTrue: [r := 1]. a := a + 8]]. c := c + 1]. ^r].
    ^self isGcHasYoung: o
  ]
  SysRtGc class >> isCtMissing: o [
    <lisp: ''ct-missing?''>
    | r i n |
    r := 0.
    (self isCtBig: o) ifTrue: [i := 0. n := self oopSize: o. [i < n] whileTrue: [((self isYoung: (self oopAt: o i: i)) and: [(Memory u8At: (Lisp at: ''ct-base'') + ((((o + 24) + (8 * i)) - (Lisp at: ''sth-base'')) >> 9)) = 0]) ifTrue: [r := 1]. i := i + 1]].
    ^r
  ]
  SysRtGc class >> isGcHasYoung: o [
    <lisp: ''gc-has-young?''>
    | r i n |
    r := self isYoung: (Memory at: o).
    (self oopFmt: o) = self fmtPtr ifTrue: [i := 0. n := self oopSize: o. [r not and: [i < n]] whileTrue: [((self isYoung: (self oopAt: o i: i)) or: [(Lisp at: ''by-n'') and: [self isBy: (self oopAt: o i: i)]]) ifTrue: [r := 1]. i := i + 1]].
    ^r
  ]
  SysRtGc class >> gcMinorRoom [
    <lisp: ''gc-minor-room!''>
    | need |
    need := ((Lisp at: ''om-free'') - (Lisp at: ''eden-base'')) + ((Lisp at: ''surv-free'') - (Lisp at: ''surv-from'')).
    ((Lisp at: ''low-space-spare-on'') and: [((((self oldFreeBytes) + ((Lisp at: ''sth-max'') - (Lisp at: ''sth-end''))) - (self lowSpaceSpareSize)) < need) and: [self lowSpaceSpareTake]]) ifTrue: [^self heapGrow: (Lisp at: ''nur-hi'') - (Lisp at: ''nur-lo'')].
    ^0
  ]
  SysRtGc class >> gcPause: k t0: t0 [
    <lisp: ''gc-pause!''>
    | d a |
    d := (Lisp call: ''instr-count'') - t0.
    a := (Lisp at: ''gc-pause-max'') + (8 * k).
    d > (Memory at: a) ifTrue: [^Memory at: a put: d].
    ^0
  ]
  SysRtGc class >> gcPauseMaxAt: k [
    <lisp: ''gc-pause-max-at''>
    ^Memory at: (Lisp at: ''gc-pause-max'') + (8 * k)
  ]
  SysRtGc class >> gcPauseReset [
    <lisp: ''gc-pause-reset!''>
    | k |
    k := 0.
    [k < self gcPauseKinds] whileTrue: [Memory at: (Lisp at: ''gc-pause-max'') + (8 * k) put: 0. k := k + 1].
    Lisp at: ''gc-rs-max'' put: 0
  ]
  SysRtGc class >> gcMinorInner: tenure [
    <lisp: ''gc-minor-inner!''>
    | n0 over o i e scan p i2 j n e2 bc |
    Lisp at: ''gc-pt-minor'' put: (Lisp call: ''instr-count'').
    Lisp at: ''ctx-touched'' put: 0.
    (Lisp at: ''rs-len'') > (Lisp at: ''gc-rs-max'') ifTrue: [Lisp at: ''gc-rs-max'' put: (Lisp at: ''rs-len'')].
    self gcMinorRoom.
    Lisp at: ''gc-moves'' put: (Lisp at: ''gc-moves'') + 1.
    (Lisp at: ''ctx-free'') ifTrue: [Lisp call: ''ctx-free-clear!''].
    (Lisp at: ''gc-verify'') ifTrue: [self gcVerifyRemembered].
    Lisp at: ''mn-tenure'' put: tenure.
    Lisp at: ''mn-from-end'' put: (Lisp at: ''surv-free'').
    Lisp at: ''mn-to'' put: ((Lisp at: ''surv-from'') = (Lisp at: ''surv-a'') ifTrue: [(Lisp at: ''surv-b'')] ifFalse: [(Lisp at: ''surv-a'')]).
    Lisp at: ''mn-to-free'' put: (Lisp at: ''mn-to'').
    Lisp at: ''mn-to-end'' put: (Lisp at: ''mn-to'') + (Lisp at: ''surv-size'').
    Lisp at: ''mn-moved'' put: 0.
    (Lisp at: ''mn-promoted'') = 0 ifTrue: [Lisp at: ''mn-promoted'' put: (SysRtBase vecNew)].
    Memory at: (Lisp at: ''mn-promoted'') + 8 put: 0.
    self gcMapRoots: #mnFwd:.
    n0 := (Lisp at: ''rs-len'').
    over := (Lisp at: ''rs-overflow'').
    over ifTrue: [o := self oldSkip: (Lisp at: ''sth-base''). self rsClearBits. Lisp at: ''rs-len'' put: 0. Lisp at: ''rs-overflow'' put: 0. n0 := 0. [o] whileTrue: [self mnScan: o. ((Lisp at: ''mn-young'') or: [self isGcCtxKeep: o]) ifTrue: [self remember: o]. o := self oldSkip: (self heapNext: o)]] ifFalse: [i := 0. [i < n0] whileTrue: [e := self rsAt: i. ((Lisp at: ''by-n'') and: [self isBy: e]) not ifTrue: [(self isCtBig: e) ifTrue: [self mnScanCards: e] ifFalse: [self mnScan: e]. ((Lisp at: ''mn-young'') or: [self isGcCtxKeep: e]) not ifTrue: [self forget: e. Memory at: (Lisp at: ''rs-data'') + (8 * i) put: 0]]. i := i + 1]].
    (Lisp at: ''by-kept'') = 0 ifTrue: [Lisp at: ''by-kept'' put: (SysRtBase vecNew)].
    scan := (Lisp at: ''mn-to'').
    [scan < (Lisp at: ''mn-to-free'') or: [((Memory at: (Lisp at: ''mn-promoted'') + 8) > 0) or: [(Memory at: (Lisp at: ''by-kept'') + 8) > 0]]] whileTrue: [self byScanKept. [scan < (Lisp at: ''mn-to-free'')] whileTrue: [self mnScan: scan. scan := self heapNext: scan]. [(Memory at: (Lisp at: ''mn-promoted'') + 8) > 0] whileTrue: [p := SysRtBase vecPop: (Lisp at: ''mn-promoted''). self mnScan: p. (self isGcCtx: p) ifTrue: [self ctxOldAdd: p]. ((Lisp at: ''mn-young'') or: [self isGcCtxKeep: p]) ifTrue: [self remember: p]]].
    i2 := 0.
    j := 0.
    n := (Lisp at: ''rs-len'').
    [i2 < n] whileTrue: [e2 := self rsAt: i2. (e2 and: [((Lisp at: ''by-n'') and: [self isBy: e2]) not]) ifTrue: [Memory at: (Lisp at: ''rs-data'') + (8 * j) put: e2. j := j + 1]. i2 := i2 + 1].
    Lisp at: ''rs-len'' put: j.
    self weakMinor.
    self bySweep.
    Lisp at: ''surv-from'' put: (Lisp at: ''mn-to'').
    Lisp at: ''surv-free'' put: (Lisp at: ''mn-to-free'').
    Lisp at: ''gc-alloc-acc'' put: (Lisp at: ''gc-alloc-acc'') + ((Lisp at: ''om-free'') - (Lisp at: ''eden-base'')).
    Lisp at: ''om-free'' put: (Lisp at: ''eden-base'').
    Lisp at: ''om-limit'' put: (Lisp at: ''eden-end'').
    (Lisp at: ''mc-young'') ifTrue: [Lisp at: ''mc-young'' put: 0. Lisp call: ''mc-flush!''].
    self gcPause: 1 t0: (Lisp at: ''gc-pt-minor'').
    "(ip-code sur les octets de la méthode avant la collecte : une instruction à part, op-h-jit après une
      sortie d''une traduction, op-h-step ; ses opérandes viennent ensuite, après le gc-check! de l''envoi ou
      du bloc : ctx-cache! les ferait lire dans le piège du JIT ou du pas à pas, 255 255, un sélecteur et un
      nombre d''arguments absurdes, #440 ; le piège des versions défaites est gardé)"
    ((Lisp at: ''ip-ctx'') as: ''Word'') ifTrue: [
      bc := ((Lisp at: ''ip-code'') ~= (Lisp at: ''stjit-trap'')) and: [((Lisp at: ''ip-code'') ~= (Lisp at: ''step-trap'')) and: [(Lisp at: ''ip-code'') ~= (Lisp at: ''opt-dead-trap'')]].
      Lisp call: ''ctx-cache!''.
      (bc and: [((Lisp at: ''ip-code'') = (Lisp at: ''stjit-trap'')) or: [(Lisp at: ''ip-code'') = (Lisp at: ''step-trap'')]]) ifTrue: [
        Lisp at: ''ip-code'' put: (self oopAt: (self oopAt: ((Lisp at: ''ip-ctx'') as: ''Word'') i: self cMethod) i: self mCode) + 24].
      ^0].
    ^0
  ]
  SysRtGc class >> gcClock [
    <lisp: ''gc-clock''>
    ^Sys op: 74 p1: 0 l1: 3 p2: 0 l2: 0
  ]
  SysRtGc class >> gcMinor [
    <lisp: ''gc-minor!''>
    | d |
    Lisp at: ''gc-t0'' put: (self gcClock).
    self gcMinorInner: 0.
    Lisp at: ''gc-count'' put: (Lisp at: ''gc-count'') + 1.
    Lisp at: ''gc-minor-count'' put: (Lisp at: ''gc-minor-count'') + 1.
    d := (self gcClock) - (Lisp at: ''gc-t0'').
    Lisp at: ''gc-minor-total'' put: (Lisp at: ''gc-minor-total'') + d.
    d > (Lisp at: ''gc-minor-max'') ifTrue: [Lisp at: ''gc-minor-max'' put: d].
    self gcNoteTime: (Lisp at: ''mn-moved'').
    ^(Lisp at: ''gc-count'')
  ]
  SysRtGc class >> gcMarkVal: v [
    <lisp: ''gc-mark-val''>
    | x m |
    ((self isImm: v) or: [(v = 0) or: [v >= (Lisp at: ''nur-lo'') and: [v < (Lisp at: ''nur-hi'')]]]) ifTrue: [^v].
    x := v.
    [(Memory at: x + 16) bitAnd: self metaReplaced] whileTrue: [x := Memory at: x].
    ((x >= (Lisp at: ''nur-lo'') and: [x < (Lisp at: ''nur-hi'')]) or: [x < (Lisp at: ''perm-hi'')]) ifTrue: [^x].
    m := Memory at: x + 16.
    (m bitAnd: self metaMark) not ifTrue: [Memory at: x + 16 put: (m bitOr: self metaMark). SysRtBase vecPush: (Lisp at: ''gc-stack'') x: x].
    ^x
  ]
  SysRtGc class >> gcMarkFields: o [
    <lisp: ''gc-mark-fields!''>
    | c c2 |
    c := Memory at: o.
    c2 := self gcMarkVal: c.
    c2 ~= c ifTrue: [Memory at: o put: c2. Lisp call: ''wb!'' with: o with: c2].
    (self oopFmt: o) = self fmtPtr ifTrue: [^self gcMarkRange: o i: 0].
    ^1
  ]
  SysRtGc class >> gcMarkRange: o i: i [
    <lisp: ''gc-mark-range!''>
    | n k e v v2 |
    n := self oopSize: o.
    k := i.
    e := (self isYoung: o) ifTrue: [n] ifFalse: [self min: n b: i + self gcMarkChunk].
    [k < e] whileTrue: [v := self oopAt: o i: k. (self isPtr: v) ifTrue: [v2 := self gcMarkVal: v. v2 ~= v ifTrue: [Memory at: o + ((k + 3) * 8) put: v2. Lisp call: ''wb-at!'' with: o with: (o + 24) + (8 * k) with: v2]]. k := k + 1].
    e < n ifTrue: [SysRtBase vecPush: (Lisp at: ''gc-stack'') x: o. SysRtBase vecPush: (Lisp at: ''gc-stack'') x: (2 * e) + 1].
    ^1 + ((e - i) quo: 8)
  ]
  SysRtGc class >> gcMarkPop [
    <lisp: ''gc-mark-pop!''>
    | e |
    e := SysRtBase vecPop: (Lisp at: ''gc-stack'').
    (e bitAnd: 1) ifTrue: [^self gcMarkRange: (SysRtBase vecPop: (Lisp at: ''gc-stack'')) i: ((e - 1) quo: 2)].
    ^self gcMarkFields: e
  ]
  SysRtGc class >> gcMarkAll [
    <lisp: ''gc-mark-all!''>
    | o n |
    (Lisp at: ''gc-stack'') = 0 ifTrue: [Lisp at: ''gc-stack'' put: (SysRtBase vecNew)].
    Memory at: (Lisp at: ''gc-stack'') + 8 put: 0.
    self gcMapRoots: #gcMarkVal:.
    o := self survFirst.
    [o] whileTrue: [self gcMarkFields: o. n := self heapNext: o. o := n < (Lisp at: ''surv-free'') ifTrue: [n] ifFalse: [0]].
    [(Memory at: (Lisp at: ''gc-stack'') + 8) > 0] whileTrue: [self gcMarkPop]
  ]
  SysRtGc class >> rsKeepMarked [
    <lisp: ''rs-keep-marked!''>
    | i j e |
    self ctxOldKeepMarked.
    i := 0.
    j := 0.
    [i < (Lisp at: ''rs-len'')] whileTrue: [e := self rsAt: i. ((self isGcMarked: e) and: [(self isGcCtxKeep: e) or: [self isGcHasYoungAny: e]]) ifTrue: [Memory at: (Lisp at: ''rs-data'') + (8 * j) put: e. j := j + 1] ifFalse: [self forget: e]. i := i + 1].
    Lisp at: ''rs-len'' put: j
  ]
  SysRtGc class >> hpKind: o rs: rs re: re [
    <lisp: ''hp-kind''>
    | m |
    (o = rs and: [rs < re]) ifTrue: [Lisp at: ''hp-next'' put: re. ^0].
    (Memory at: o) = 1 ifTrue: [Lisp at: ''hp-next'' put: o + 8. ^0].
    m := Memory at: o + 16.
    Lisp at: ''hp-next'' put: (self heapNext: o).
    (m bitAnd: 3) = self fmtFree ifTrue: [^0].
    (m bitAnd: self metaMark) ifTrue: [^1].
    ^2
  ]
  SysRtGc class >> gcSymStep: n [
    <lisp: ''gc-sym-step!''>
    | i e k cases |
    (Lisp at: ''gc-sym-pos'') < 0 ifTrue: [^0].
    i := (Lisp at: ''gc-sym-pos'').
    e := self min: (Memory at: (Lisp at: ''sym-table'') + 16) b: (Lisp at: ''gc-sym-pos'') + n.
    k := 0.
    [i < e] whileTrue: [(Memory at: (Memory at: (Lisp at: ''sym-table'') + 0) + (i * 8)) ifTrue: [Memory at: (Memory at: (Lisp at: ''sym-table'') + 8) + (i * 8) put: (self gcMarkVal: (Memory at: (Memory at: (Lisp at: ''sym-table'') + 8) + (i * 8))). k := k + 1]. i := i + 1].
    cases := e - (Lisp at: ''gc-sym-pos'').
    Lisp at: ''gc-sym-pos'' put: (e >= (Memory at: (Lisp at: ''sym-table'') + 16) ifTrue: [-1] ifFalse: [e]).
    ^(1 + k) + (cases quo: 8)
  ]
  SysRtGc class >> gcStartCycle [
    <lisp: ''gc-start-cycle!''>
    | o n |
    self bySettle.
    self gcPaceStart.
    (Lisp at: ''gc-stack'') = 0 ifTrue: [Lisp at: ''gc-stack'' put: (SysRtBase vecNew)].
    Memory at: (Lisp at: ''gc-stack'') + 8 put: 0.
    Lisp at: ''gc-phase'' put: 1.
    Lisp at: ''gc-marking'' put: 1.
    Lisp at: ''fwd-cycle-base'' put: (Lisp at: ''fwd-count'').
    self gcMapRootsButSymbols: #gcMarkVal:.
    Lisp at: ''gc-sym-pos'' put: ((Lisp at: ''sym-table'') ifTrue: [0] ifFalse: [-1]).
    Lisp at: ''gc-perm-pos'' put: ((Lisp at: ''perm-hi'') > 0 ifTrue: [0] ifFalse: [-1]).
    o := self survFirst.
    [o] whileTrue: [self gcMarkFields: o. n := self heapNext: o. o := n < (Lisp at: ''surv-free'') ifTrue: [n] ifFalse: [0]]
  ]
  SysRtGc class >> gcMarkStep: budget [
    <lisp: ''gc-mark-step!''>
    | k |
    k := (self gcSymStep: 8 * budget) + (self gcPermStep: 64 * budget).
    [k < budget and: [(Memory at: (Lisp at: ''gc-stack'') + 8) > 0]] whileTrue: [k := k + (self gcMarkPop)].
    Lisp at: ''gc-marked-cycle'' put: (Lisp at: ''gc-marked-cycle'') + k.
    ((Memory at: (Lisp at: ''gc-stack'') + 8) = 0 and: [((Lisp at: ''gc-sym-pos'') < 0) and: [(Lisp at: ''gc-perm-pos'') < 0]]) ifTrue: [^self gcRemark].
    ^0
  ]
  SysRtGc class >> gcRemark [
    <lisp: ''gc-remark!''>
    | t i e o o2 n d |
    Lisp at: ''gc-pt-remark'' put: (Lisp call: ''instr-count'').
    Lisp at: ''gc-sym-pos'' put: -1.
    t := self gcClock.
    self gcMinorInner: 0.
    self gcMapRoots: #gcMarkVal:.
    (Lisp at: ''gc-perm-pos'') >= 0 ifTrue: [self gcPermStep: (Lisp at: ''perm-ncards'')].
    i := 0.
    [i < (Lisp at: ''rs-len'')] whileTrue: [e := self rsAt: i. ((self isGcMarked: e) and: [(self isCtBig: e) not]) ifTrue: [self gcMarkFields: e]. i := i + 1].
    (Lisp at: ''rs-overflow'') ifTrue: [o := self oldSkip: (Lisp at: ''sth-base''). [o] whileTrue: [((self isGcCtx: o) and: [self isGcMarked: o]) ifTrue: [self gcMarkFields: o]. o := self oldSkip: (self heapNext: o)]].
    o2 := self survFirst.
    [o2] whileTrue: [self gcMarkFields: o2. n := self heapNext: o2. o2 := n < (Lisp at: ''surv-free'') ifTrue: [n] ifFalse: [0]].
    [(Memory at: (Lisp at: ''gc-stack'') + 8) > 0] whileTrue: [self gcMarkPop].
    self weakOld.
    self rsKeepMarked.
    Lisp call: ''mc-flush!''.
    (Lisp at: ''fwd-count'') = (Lisp at: ''fwd-cycle-base'') ifTrue: [Lisp at: ''fwd-live'' put: 0].
    Lisp at: ''gc-marking'' put: 0.
    Lisp at: ''gc-phase'' put: 2.
    self flClear.
    Lisp at: ''sw-pos'' put: (self max: (Lisp at: ''sth-base'') b: (Lisp at: ''perm-hi'')).
    Lisp at: ''sw-run'' put: 0.
    d := (self gcClock) - t.
    d > (Lisp at: ''gc-remark-max'') ifTrue: [Lisp at: ''gc-remark-max'' put: d].
    ^self gcPause: 2 t0: (Lisp at: ''gc-pt-remark'')
  ]
  SysRtGc class >> sweepFlush: p [
    <lisp: ''sweep-flush!''>
    (Lisp at: ''sw-run'') ifTrue: [self flFree: (Lisp at: ''sw-run'') n: p - (Lisp at: ''sw-run''). Lisp at: ''sw-run'' put: 0. ^0].
    ^0
  ]
  SysRtGc class >> gcSweepStep: budget [
    <lisp: ''gc-sweep-step!''>
    | o end k nx |
    o := (Lisp at: ''sw-pos'').
    end := self min: (Lisp at: ''sth-end'') b: (Lisp at: ''sw-pos'') + budget.
    [o < end] whileTrue: [(o = (Lisp at: ''ol-free'') and: [(Lisp at: ''ol-free'') < (Lisp at: ''ol-limit'')]) ifTrue: [self sweepFlush: o. o := (Lisp at: ''ol-limit'')] ifFalse: [k := self hpKind: o rs: 0 re: 0. nx := (Lisp at: ''hp-next''). k = 1 ifTrue: [Memory at: o + 16 put: ((Memory at: o + 16) bitXor: self metaMark). self sweepFlush: o] ifFalse: [k = 2 ifTrue: [Lisp at: ''gc-freed-cycle'' put: (Lisp at: ''gc-freed-cycle'') + (nx - o)]. (Lisp at: ''sw-run'') = 0 ifTrue: [Lisp at: ''sw-run'' put: o]]. o := nx]].
    Lisp at: ''sw-pos'' put: o.
    o >= (Lisp at: ''sth-end'') ifTrue: [^self gcSweepDone].
    ^0
  ]
  SysRtGc class >> gcSweepDone [
    <lisp: ''gc-sweep-done!''>
    self sweepFlush: (Lisp at: ''sth-end'').
    Lisp at: ''gc-marked-last'' put: (Lisp at: ''gc-marked-cycle'').
    Lisp at: ''gc-marked-cycle'' put: 0.
    Lisp at: ''gc-freed-last'' put: (Lisp at: ''gc-freed-cycle'').
    Lisp at: ''gc-freed-cycle'' put: 0.
    Lisp at: ''gc-phase'' put: 0.
    Lisp at: ''sw-pos'' put: 0.
    Lisp at: ''gc-cycles'' put: (Lisp at: ''gc-cycles'') + 1.
    self heapGrowToGoal.
    self lowSpaceCheck.
    Lisp at: ''gc-trigger'' put: ((Lisp at: ''gc-eager'') ifTrue: [(Lisp at: ''sth-end'')] ifFalse: [self max: (Lisp at: ''gc-want'') + (2 * ((Lisp at: ''nur-hi'') - (Lisp at: ''nur-lo''))) b: ((self oldFreeBytes) quo: 2)])
  ]
  SysRtGc class >> runawayCheck: size [
    <lisp: ''runaway-check!''>
    | now w a freed di dw da |
    now := Lisp call: ''instr-count''.
    w := (Lisp at: ''gc-work-total'') + (Lisp at: ''gc-fallback-work'').
    a := self allocTotal.
    freed := (Lisp at: ''gc-freed-last'') + ((Lisp at: ''by-freed'') - (Lisp at: ''runaway-b0'')).
    Lisp at: ''runaway-b0'' put: (Lisp at: ''by-freed'').
    di := now - (Lisp at: ''runaway-t0'').
    dw := w - (Lisp at: ''runaway-w0'').
    da := a - (Lisp at: ''runaway-a0'').
    ((Lisp at: ''sth-end'') < ((Lisp at: ''sth-max'') - (self lowSpaceSpare)) or: [((10 * freed) >= size) or: [(Lisp at: ''low-space-pct'') < 75]]) ifTrue: [Lisp at: ''runaway-count'' put: 0. ^0].
    (100 * da) >= size ifTrue: [Lisp at: ''runaway-t0'' put: now. Lisp at: ''runaway-w0'' put: w. Lisp at: ''runaway-a0'' put: a. (di > 0 and: [(2 * dw) >= di]) ifTrue: [Lisp at: ''runaway-count'' put: (Lisp at: ''runaway-count'') + 1. ^0]. Lisp at: ''runaway-count'' put: 0. ^0].
    ^0
  ]
  SysRtGc class >> lowSpaceCheck [
    <lisp: ''low-space-check!''>
    | size |
    size := (Lisp at: ''sth-max'') - (Lisp at: ''sth-base'').
    Lisp at: ''low-space-pct'' put: (size > 0 ifTrue: [(100 * (((Lisp at: ''sth-end'') - (Lisp at: ''sth-base'')) - (self oldFreeBytes))) quo: size] ifFalse: [0]).
    self runawayCheck: size.
    Lisp at: ''low-space-level'' put: ((Lisp at: ''low-space-spare-taken'') ifTrue: [4] ifFalse: [(Lisp at: ''runaway-count'') >= 3 ifTrue: [3] ifFalse: [(Lisp at: ''low-space-pct'') >= 90 ifTrue: [2] ifFalse: [(Lisp at: ''low-space-pct'') >= 75 ifTrue: [1] ifFalse: [0]]]]).
    (Lisp at: ''low-space-pct'') < 60 ifTrue: [Lisp at: ''low-space-signaled'' put: 0].
    ((Lisp at: ''low-space-signaled'') = 3 and: [(Lisp at: ''low-space-level'') < 3]) ifTrue: [Lisp at: ''low-space-signaled'' put: (Lisp at: ''low-space-level'')].
    (Lisp at: ''low-space-level'') > (Lisp at: ''low-space-signaled'') ifTrue: [Lisp at: ''low-space-signaled'' put: (Lisp at: ''low-space-level''). Lisp at: ''low-space-due'' put: 1].
    ((Lisp at: ''low-space-spare-taken'') and: [(Lisp at: ''low-space-pct'') < 60]) ifTrue: [Lisp at: ''low-space-spare-taken'' put: 0. Lisp at: ''low-space-spare-on'' put: 1. Lisp at: ''low-space-level'' put: ((Lisp at: ''runaway-count'') >= 3 ifTrue: [3] ifFalse: [(Lisp at: ''low-space-pct'') >= 90 ifTrue: [2] ifFalse: [(Lisp at: ''low-space-pct'') >= 75 ifTrue: [1] ifFalse: [0]]]). ^0].
    ^0
  ]
  SysRtGc class >> lowSpaceNotify [
    <lisp: ''low-space-notify!''>
    (Lisp at: ''low-space-due'') ifTrue: [Lisp at: ''low-space-due'' put: 0. ((Lisp at: ''gc-runaway-fatal'') and: [(Lisp at: ''low-space-level'') = 3]) ifTrue: [Lisp call: ''st-puts'' with: ''GC : emballement (tas au maximum, le GC prend presque tout pour presque rien)''. Sys putChar: 10. self gcHeapFull]. (Lisp at: ''low-space-sem'') ifTrue: [^Lisp call: ''sem-signal!'' with: (Lisp at: ''low-space-sem'')]. ^0].
    ^0
  ]
  SysRtGc class >> lowSpaceSpareSize [
    <lisp: ''low-space-spare-size''>
    (Lisp at: ''gc-heap-initial'') ifTrue: [^self max: (self max: 1048576 b: (((Lisp at: ''sth-max'') - (Lisp at: ''sth-base'')) quo: 32)) b: 2 * ((Lisp at: ''nur-hi'') - (Lisp at: ''nur-lo''))].
    ^0
  ]
  SysRtGc class >> lowSpaceSpare [
    <lisp: ''low-space-spare''>
    (Lisp at: ''low-space-spare-on'') ifTrue: [^self lowSpaceSpareSize].
    ^0
  ]
  SysRtGc class >> lowSpaceSpareTake [
    <lisp: ''low-space-spare-take!''>
    ((Lisp at: ''low-space-spare-on'') and: [(self lowSpaceSpareSize) > 0]) ifTrue: [Lisp at: ''low-space-spare-on'' put: 0. Lisp at: ''low-space-spare-taken'' put: 1. Lisp at: ''low-space-level'' put: 4. Lisp at: ''low-space-signaled'' put: 4. Lisp at: ''low-space-due'' put: 1. ^1].
    ^0
  ]
  SysRtGc class >> gcFinishCycle [
    <lisp: ''gc-finish-cycle!''>
    (Lisp at: ''gc-phase'') = 1 ifTrue: [[(Memory at: (Lisp at: ''gc-stack'') + 8) > 0] whileTrue: [self gcMarkPop]. self gcRemark].
    (Lisp at: ''gc-phase'') = 2 ifTrue: [^self gcSweepStep: (Lisp at: ''sth-end'')].
    ^0
  ]
  SysRtGc class >> gcFullStepTime: c0 [
    <lisp: ''gc-full-step-time!''>
    Lisp at: ''gc-full-steps-time'' put: (Lisp at: ''gc-full-steps-time'') + ((self gcClock) - c0)
  ]
  SysRtGc class >> gcFullStep [
    <lisp: ''gc-full-step!''>
    | t0 |
    t0 := Lisp call: ''instr-count''.
    (Lisp at: ''gc-phase'') = 1 ifTrue: [self gcMarkStep: self gcFullMarkBudget] ifFalse: [(Lisp at: ''gc-phase'') = 2 ifTrue: [self gcSweepStep: self gcFullSweepBudget]].
    self gcPause: 6 t0: t0.
    (Lisp at: ''gc-alloc-retries'') ifTrue: [Lisp at: ''gc-fallback-work'' put: (Lisp at: ''gc-fallback-work'') + ((Lisp call: ''instr-count'') - t0)].
    ^self lowSpaceNotify
  ]
  SysRtGc class >> gcPaceStart [
    <lisp: ''gc-pace-start!''>
    Lisp at: ''gc-pace-mark'' put: (Lisp at: ''gc-old-alloc'').
    Lisp at: ''gc-pace-room'' put: (self max: 4 * ((Lisp at: ''nur-hi'') - (Lisp at: ''nur-lo'')) b: (((self oldFreeBytes) + (self max: 0 b: ((Lisp at: ''sth-max'') - (self lowSpaceSpare)) - (Lisp at: ''sth-end''))) quo: 2))
  ]
  SysRtGc class >> gcPaceBudget: base work: work [
    <lisp: ''gc-pace-budget''>
    | d |
    d := (Lisp at: ''gc-old-alloc'') - (Lisp at: ''gc-pace-mark'').
    Lisp at: ''gc-pace-mark'' put: (Lisp at: ''gc-old-alloc'').
    ^self max: base b: ((2 * work) quo: (self max: 1 b: ((Lisp at: ''gc-pace-room'') quo: (self max: 1 b: d))))
  ]
  SysRtGc class >> gcIncrementalWork [
    <lisp: ''gc-incremental-work!''>
    | t0 |
    t0 := Lisp call: ''instr-count''.
    (Lisp at: ''gc-phase'') = 0 ifTrue: [(self oldFreeBytes) < (Lisp at: ''gc-trigger'') ifTrue: [self gcStartCycle]] ifFalse: [(Lisp at: ''gc-phase'') = 1 ifTrue: [self gcMarkStep: (self gcPaceBudget: (Lisp at: ''gc-mark-budget'') work: (self max: (Lisp at: ''gc-marked-last'') b: ((((Lisp at: ''sth-end'') - (Lisp at: ''sth-base'')) - (self oldFreeBytes)) quo: 64)))] ifFalse: [self gcSweepStep: (self gcPaceBudget: (Lisp at: ''gc-sweep-budget'') work: (Lisp at: ''sth-end'') - (Lisp at: ''sth-base''))]].
    ^self gcPause: 3 t0: t0
  ]
  SysRtGc class >> gcIdleWork [
    <lisp: ''gc-idle-work!''>
    | k |
    (Lisp at: ''gc-phase'') = 1 ifTrue: [k := self gcSymStep: 8 * (Lisp at: ''gc-mark-budget''). [k < (Lisp at: ''gc-mark-budget'') and: [(Memory at: (Lisp at: ''gc-stack'') + 8) > 0]] whileTrue: [k := k + (self gcMarkPop)]. ^0].
    (Lisp at: ''gc-phase'') = 2 ifTrue: [^self gcSweepStep: (Lisp at: ''gc-sweep-budget'')].
    ^0
  ]
  SysRtGc class >> weakNew: v [
    <lisp: ''weak-new!''>
    | i |
    (Lisp at: ''weak-cells'') = 0 ifTrue: [Lisp at: ''weak-cells'' put: (SysRtBase vecNew). Lisp at: ''weak-free'' put: (SysRtBase vecNew)].
    (Memory at: (Lisp at: ''weak-free'') + 8) > 0 ifTrue: [i := SysRtBase vecPop: (Lisp at: ''weak-free''). SysRtBase vecSet: (Lisp at: ''weak-cells'') i: i x: v. ^i].
    SysRtBase vecPush: (Lisp at: ''weak-cells'') x: v.
    ^(Memory at: (Lisp at: ''weak-cells'') + 8) - 1
  ]
  SysRtGc class >> isWeakValid: i [
    <lisp: ''weak-valid?''>
    ^(Lisp at: ''weak-cells'') and: [(i >= 0) and: [(i < (Memory at: (Lisp at: ''weak-cells'') + 8)) and: [(SysRtBase vecGet: (Lisp at: ''weak-cells'') i: i) ~= 0]]]
  ]
  SysRtGc class >> weakGet: i [
    <lisp: ''weak-get''>
    | v |
    v := SysRtBase vecGet: (Lisp at: ''weak-cells'') i: i.
    (Lisp at: ''gc-marking'') ifTrue: [self gcShade: v].
    ^v
  ]
  SysRtGc class >> weakFree: i [
    <lisp: ''weak-free!''>
    SysRtBase vecSet: (Lisp at: ''weak-cells'') i: i x: 0.
    ^SysRtBase vecPush: (Lisp at: ''weak-free'') x: i
  ]
  SysRtGc class >> weakDead: i [
    <lisp: ''weak-dead!''>
    SysRtBase vecSet: (Lisp at: ''weak-cells'') i: i x: (Lisp at: ''st-nil'').
    Lisp at: ''weak-cleared'' put: (Lisp at: ''weak-cleared'') + 1.
    Lisp at: ''weak-signal'' put: 1
  ]
  SysRtGc class >> weakMinor [
    <lisp: ''weak-minor!''>
    | i n v x done m |
    (Lisp at: ''weak-cells'') ifTrue: [i := 0. n := Memory at: (Lisp at: ''weak-cells'') + 8. [i < n] whileTrue: [v := SysRtBase vecGet: (Lisp at: ''weak-cells'') i: i. (v ~= 0 and: [(self isPtr: v) and: [(v >= (Lisp at: ''eden-base'') and: [v < (Lisp at: ''eden-end'')]) or: [v >= (Lisp at: ''surv-from'') and: [v < (Lisp at: ''mn-from-end'')]]]]) ifTrue: [x := v. done := 0. [done not] whileTrue: [m := Memory at: x + 16. (m bitAnd: self metaMark) ifTrue: [x := Memory at: x. done := 1] ifFalse: [(m bitAnd: self metaReplaced) ifTrue: [x := Memory at: x. ((x >= (Lisp at: ''eden-base'') and: [x < (Lisp at: ''eden-end'')]) or: [x >= (Lisp at: ''surv-from'') and: [x < (Lisp at: ''mn-from-end'')]]) not ifTrue: [done := 1]] ifFalse: [x := 0. done := 1]]]. x = 0 ifTrue: [self weakDead: i] ifFalse: [SysRtBase vecSet: (Lisp at: ''weak-cells'') i: i x: x]] ifFalse: [((Lisp at: ''by-n'') and: [self isBy: v]) ifTrue: [self weakDead: i]]. i := i + 1]. ^0].
    ^0
  ]
  SysRtGc class >> weakOld [
    <lisp: ''weak-old!''>
    | i n v x |
    (Lisp at: ''weak-cells'') ifTrue: [i := 0. n := Memory at: (Lisp at: ''weak-cells'') + 8. [i < n] whileTrue: [v := SysRtBase vecGet: (Lisp at: ''weak-cells'') i: i. (v ~= 0 and: [(self isPtr: v) and: [(v >= (Lisp at: ''sth-base'')) and: [v < (Lisp at: ''sth-end'')]]]) ifTrue: [x := v. [x >= (Lisp at: ''sth-base'') and: [(x < (Lisp at: ''sth-end'')) and: [(Memory at: x + 16) bitAnd: self metaReplaced]]] whileTrue: [x := Memory at: x]. (x >= (Lisp at: ''nur-lo'') and: [x < (Lisp at: ''nur-hi'')]) ifTrue: [SysRtBase vecSet: (Lisp at: ''weak-cells'') i: i x: x] ifFalse: [(self isGcMarked: x) ifTrue: [SysRtBase vecSet: (Lisp at: ''weak-cells'') i: i x: x] ifFalse: [self weakDead: i]]]. i := i + 1]. ^0].
    ^0
  ]
  SysRtGc class >> weakReloc [
    <lisp: ''weak-reloc!''>
    | i n v |
    (Lisp at: ''weak-cells'') ifTrue: [i := 0. n := Memory at: (Lisp at: ''weak-cells'') + 8. [i < n] whileTrue: [v := SysRtBase vecGet: (Lisp at: ''weak-cells'') i: i. (v ~= 0 and: [self isPtr: v]) ifTrue: [SysRtBase vecSet: (Lisp at: ''weak-cells'') i: i x: (self cgNew: v)]. i := i + 1]. ^0].
    ^0
  ]
  SysRtGc class >> weakNotify [
    <lisp: ''weak-notify!''>
    ((Lisp at: ''weak-signal'') and: [(Lisp at: ''weak-sem'')]) ifTrue: [Lisp at: ''weak-signal'' put: 0. ^Lisp call: ''sem-signal!'' with: (Lisp at: ''weak-sem'')].
    ^0
  ]
  SysRtGc class >> cgNew: p [
    <lisp: ''cg-new''>
    | lo hi mid |
    ((self isImm: p) or: [(p = 0) or: [(p < (Lisp at: ''sth-base'')) or: [p >= (Lisp at: ''sth-end'')]]]) ifTrue: [^p].
    lo := 0.
    hi := (Memory at: (Lisp at: ''cg-gaps'') + 8) quo: 2.
    [lo < hi] whileTrue: [mid := (lo + hi) quo: 2. (SysRtBase vecGet: (Lisp at: ''cg-gaps'') i: 2 * mid) <= p ifTrue: [lo := mid + 1] ifFalse: [hi := mid]].
    lo = 0 ifTrue: [^p].
    ^p - (SysRtBase vecGet: (Lisp at: ''cg-gaps'') i: (2 * lo) - 1)
  ]
  SysRtGc class >> gcCompact [
    <lisp: ''gc-compact!''>
    ^self gcCompactInner: 1
  ]
  SysRtGc class >> gcCompactOld [
    <lisp: ''gc-compact-old!''>
    ^self gcCompactInner: 0
  ]
  SysRtGc class >> cgRelocFields: o [
    <lisp: ''cg-reloc-fields!''>
    | i n v |
    Memory at: o put: (self cgNew: (Memory at: o)).
    (self oopFmt: o) = self fmtPtr ifTrue: [i := 0. n := self oopSize: o. [i < n] whileTrue: [v := self oopAt: o i: i. (self isPtr: v) ifTrue: [Memory at: o + ((i + 3) * 8) put: (self cgNew: v)]. i := i + 1]. ^0].
    ^0
  ]
  SysRtGc class >> gcCompactInner: tenure [
    <lisp: ''gc-compact-inner!''>
    | o run cum live rs re k nx y n i k2 nx2 k3 nx3 d i2 n2 |
    self bySettle.
    Lisp at: ''ctx-touched'' put: 0.
    Lisp at: ''gc-pt-compact'' put: (Lisp call: ''instr-count'').
    Lisp at: ''gc-t0'' put: (self gcClock).
    self gcFinishCycle.
    self permOff.
    self gcMinorInner: tenure.
    self gcMarkAll.
    self weakOld.
    self rsKeepMarked.
    (Lisp at: ''cg-gaps'') = 0 ifTrue: [Lisp at: ''cg-gaps'' put: (SysRtBase vecNew)].
    Memory at: (Lisp at: ''cg-gaps'') + 8 put: 0.
    o := (Lisp at: ''sth-base'').
    run := 0.
    cum := 0.
    live := 0.
    rs := (Lisp at: ''ol-free'').
    re := (Lisp at: ''ol-limit'').
    [o < (Lisp at: ''sth-end'')] whileTrue: [k := self hpKind: o rs: rs re: re. nx := (Lisp at: ''hp-next''). k = 1 ifTrue: [run ifTrue: [cum := cum + (o - run). SysRtBase vecPush: (Lisp at: ''cg-gaps'') x: o. SysRtBase vecPush: (Lisp at: ''cg-gaps'') x: cum. run := 0]. live := live + (nx - o)] ifFalse: [run = 0 ifTrue: [run := o]]. o := nx].
    self gcMapRoots: #cgNew:.
    self weakReloc.
    y := self survFirst.
    [y] whileTrue: [self cgRelocFields: y. n := self heapNext: y. y := n < (Lisp at: ''surv-free'') ifTrue: [n] ifFalse: [0]].
    i := 0.
    [i < (Lisp at: ''rs-len'')] whileTrue: [Memory at: (Lisp at: ''rs-data'') + (8 * i) put: (self cgNew: (self rsAt: i)). i := i + 1].
    o := (Lisp at: ''sth-base'').
    [o < (Lisp at: ''sth-end'')] whileTrue: [k2 := self hpKind: o rs: rs re: re. nx2 := (Lisp at: ''hp-next''). k2 = 1 ifTrue: [self cgRelocFields: o]. o := nx2].
    o := (Lisp at: ''sth-base'').
    [o < (Lisp at: ''sth-end'')] whileTrue: [k3 := self hpKind: o rs: rs re: re. nx3 := (Lisp at: ''hp-next''). k3 = 1 ifTrue: [d := self cgNew: o. Memory at: o + 16 put: ((Memory at: o + 16) bitXor: self metaMark). d ~= o ifTrue: [Memory copyTo: d from: o count: nx3 - o]]. o := nx3].
    self flClear.
    Lisp at: ''ol-free'' put: (Lisp at: ''sth-base'') + live.
    Lisp at: ''ol-limit'' put: (Lisp at: ''sth-end'').
    self rsClearBits.
    self ctxOldRebuild.
    (Lisp at: ''rs-overflow'') ifTrue: [tenure ifTrue: [Lisp at: ''rs-len'' put: 0. Lisp at: ''rs-overflow'' put: 0. self rsRememberContexts]] ifFalse: [i2 := 0. n2 := (Lisp at: ''rs-len''). Lisp at: ''rs-len'' put: 0. [i2 < n2] whileTrue: [self remember: (self rsAt: i2). i2 := i2 + 1]].
    Lisp at: ''gc-count'' put: (Lisp at: ''gc-count'') + 1.
    Lisp at: ''gc-compactions'' put: (Lisp at: ''gc-compactions'') + 1.
    self gcNoteTime: live.
    self gcAfter.
    self gcPause: 5 t0: (Lisp at: ''gc-pt-compact'').
    ^(Lisp at: ''gc-count'')
  ]
  SysRtGc class >> rootsMap: f [
    <lisp: ''roots-map!''>
    Lisp at: ''st-nil'' put: (f value: (Lisp at: ''st-nil'')).
    Lisp at: ''st-true'' put: (f value: (Lisp at: ''st-true'')).
    Lisp at: ''st-false'' put: (f value: (Lisp at: ''st-false'')).
    Lisp at: ''cls-object'' put: (f value: (Lisp at: ''cls-object'')).
    Lisp at: ''cls-class'' put: (f value: (Lisp at: ''cls-class'')).
    Lisp at: ''cls-metaclass'' put: (f value: (Lisp at: ''cls-metaclass'')).
    Lisp at: ''cls-undefined'' put: (f value: (Lisp at: ''cls-undefined'')).
    Lisp at: ''cls-boolean'' put: (f value: (Lisp at: ''cls-boolean'')).
    Lisp at: ''cls-true'' put: (f value: (Lisp at: ''cls-true'')).
    Lisp at: ''cls-false'' put: (f value: (Lisp at: ''cls-false'')).
    Lisp at: ''cls-smallint'' put: (f value: (Lisp at: ''cls-smallint'')).
    Lisp at: ''cls-float'' put: (f value: (Lisp at: ''cls-float'')).
    Lisp at: ''cls-smallfloat'' put: (f value: (Lisp at: ''cls-smallfloat'')).
    Lisp at: ''cls-boxedfloat'' put: (f value: (Lisp at: ''cls-boxedfloat'')).
    Lisp at: ''cls-lpi'' put: (f value: (Lisp at: ''cls-lpi'')).
    Lisp at: ''cls-lni'' put: (f value: (Lisp at: ''cls-lni'')).
    Lisp at: ''cls-array'' put: (f value: (Lisp at: ''cls-array'')).
    Lisp at: ''cls-string'' put: (f value: (Lisp at: ''cls-string'')).
    Lisp at: ''cls-symbol'' put: (f value: (Lisp at: ''cls-symbol'')).
    Lisp at: ''cls-bytearray'' put: (f value: (Lisp at: ''cls-bytearray'')).
    Lisp at: ''cls-method'' put: (f value: (Lisp at: ''cls-method'')).
    Lisp at: ''cls-context'' put: (f value: (Lisp at: ''cls-context'')).
    Lisp at: ''cls-block'' put: (f value: (Lisp at: ''cls-block'')).
    Lisp at: ''cls-assoc'' put: (f value: (Lisp at: ''cls-assoc'')).
    Lisp at: ''cls-character'' put: (f value: (Lisp at: ''cls-character'')).
    (Lisp at: ''cls-process'') ifTrue: [Lisp at: ''cls-process'' put: (f value: (Lisp at: ''cls-process''))].
    (Lisp at: ''cls-smirror'') ifTrue: [Lisp at: ''cls-smirror'' put: (f value: (Lisp at: ''cls-smirror''))].
    (Lisp at: ''cls-vatsyms'') ifTrue: [Lisp at: ''cls-vatsyms'' put: (f value: (Lisp at: ''cls-vatsyms''))].
    (Lisp at: ''cls-vat'') ifTrue: [Lisp at: ''cls-vat'' put: (f value: (Lisp at: ''cls-vat''))].
    (Lisp at: ''st-smirror'') ifTrue: [Lisp at: ''st-smirror'' put: (f value: (Lisp at: ''st-smirror''))].
    (Lisp at: ''cls-capa'') ifTrue: [Lisp at: ''cls-capa'' put: (f value: (Lisp at: ''cls-capa''))].
    (Lisp at: ''cls-pcell'') ifTrue: [Lisp at: ''cls-pcell'' put: (f value: (Lisp at: ''cls-pcell''))].
    (Lisp at: ''st-capa'') ifTrue: [Lisp at: ''st-capa'' put: (f value: (Lisp at: ''st-capa''))].
    Lisp at: ''st-chartab'' put: (f value: (Lisp at: ''st-chartab'')).
    Lisp at: ''st-globals'' put: (f value: (Lisp at: ''st-globals'')).
    ((Lisp at: ''ip-ctx'') as: ''Word'') ifTrue: [Lisp at: ''ip-ctx'' put: (f value: ((Lisp at: ''ip-ctx'') as: ''Word''))].
    (Lisp at: ''prim-method'') ifTrue: [Lisp at: ''prim-method'' put: (f value: (Lisp at: ''prim-method''))].
    (Lisp at: ''st-result'') ifTrue: [Lisp at: ''st-result'' put: (f value: (Lisp at: ''st-result''))].
    (Lisp at: ''st-procs'') ifTrue: [Lisp at: ''st-procs'' put: (f value: (Lisp at: ''st-procs''))].
    (Lisp at: ''st-ready'') ifTrue: [Lisp at: ''st-ready'' put: (f value: (Lisp at: ''st-ready''))].
    (Lisp at: ''weak-sem'') ifTrue: [Lisp at: ''weak-sem'' put: (f value: (Lisp at: ''weak-sem''))].
    (Lisp at: ''low-space-sem'') ifTrue: [Lisp at: ''low-space-sem'' put: (f value: (Lisp at: ''low-space-sem''))].
    (Lisp at: ''step-proc'') ifTrue: [Lisp at: ''step-proc'' put: (f value: (Lisp at: ''step-proc''))].
    (Lisp at: ''step-ctx'') ifTrue: [Lisp at: ''step-ctx'' put: (f value: (Lisp at: ''step-ctx''))].
    (Lisp at: ''step-home'') ifTrue: [Lisp at: ''step-home'' put: (f value: (Lisp at: ''step-home''))].
    (Lisp at: ''step-target'') ifTrue: [Lisp at: ''step-target'' put: (f value: (Lisp at: ''step-target''))].
    (Lisp at: ''step-last'') ifTrue: [Lisp at: ''step-last'' put: (f value: (Lisp at: ''step-last''))].
    (Lisp at: ''step-block'') ifTrue: [Lisp at: ''step-block'' put: (f value: (Lisp at: ''step-block''))].
    (Lisp at: ''step-stop-ctx'') ifTrue: [Lisp at: ''step-stop-ctx'' put: (f value: (Lisp at: ''step-stop-ctx''))].
    ((Lisp at: ''ip-proc'') as: ''Word'') ifTrue: [Lisp at: ''ip-proc'' put: (f value: ((Lisp at: ''ip-proc'') as: ''Word''))].
    (Lisp at: ''st-irq-rcv'') ifTrue: [Lisp at: ''st-irq-rcv'' put: (f value: (Lisp at: ''st-irq-rcv''))].
    (Lisp at: ''st-irq-method'') ifTrue: [Lisp at: ''st-irq-method'' put: (f value: (Lisp at: ''st-irq-method''))].
    (Lisp at: ''st-idle-proc'') ifTrue: [Lisp at: ''st-idle-proc'' put: (f value: (Lisp at: ''st-idle-proc''))].
    (Lisp at: ''st-inject-method'') ifTrue: [Lisp at: ''st-inject-method'' put: (f value: (Lisp at: ''st-inject-method''))].
    (Lisp at: ''st-input-sem'') ifTrue: [Lisp at: ''st-input-sem'' put: (f value: (Lisp at: ''st-input-sem''))].
    (Lisp at: ''st-sys-early'') ifTrue: [Lisp at: ''st-sys-early'' put: (f value: (Lisp at: ''st-sys-early''))].
    (Lisp at: ''st-dirty'') ifTrue: [Lisp at: ''st-dirty'' put: (f value: (Lisp at: ''st-dirty''))].
    (Lisp at: ''prof-objs'') ifTrue: [Lisp at: ''prof-objs'' put: (f value: (Lisp at: ''prof-objs''))].
    (Lisp at: ''stjit-profiles'') ifTrue: [Lisp at: ''stjit-profiles'' put: (f value: (Lisp at: ''stjit-profiles''))].
    (Lisp at: ''opt-entries'') ifTrue: [Lisp at: ''opt-entries'' put: (f value: (Lisp at: ''opt-entries''))].
    (Lisp at: ''opt-queue'') ifTrue: [Lisp at: ''opt-queue'' put: (f value: (Lisp at: ''opt-queue''))].
    (Lisp at: ''opt-sem'') ifTrue: [Lisp at: ''opt-sem'' put: (f value: (Lisp at: ''opt-sem''))].
    (Lisp at: ''opt-map-class'') ifTrue: [Lisp at: ''opt-map-class'' put: (f value: (Lisp at: ''opt-map-class''))].
    (Lisp at: ''cls-proxy'') ifTrue: [Lisp at: ''cls-proxy'' put: (f value: (Lisp at: ''cls-proxy''))].
    (Lisp at: ''proxy-sels'') ifTrue: [Lisp at: ''proxy-sels'' put: (f value: (Lisp at: ''proxy-sels'')). ^0].
    ^0
  ]
  SysRtGc class >> gcMapRoots: f [
    <lisp: ''gc-map-roots!''>
    | i |
    self gcMapRootsButSymbols: f.
    (Lisp at: ''sym-table'') ifTrue: [i := 0. [i < (Memory at: (Lisp at: ''sym-table'') + 16)] whileTrue: [(Memory at: (Memory at: (Lisp at: ''sym-table'') + 0) + (i * 8)) ifTrue: [Memory at: (Memory at: (Lisp at: ''sym-table'') + 8) + (i * 8) put: (f value: (Memory at: (Memory at: (Lisp at: ''sym-table'') + 8) + (i * 8)))]. i := i + 1]. ^0].
    ^0
  ]
  SysRtGc class >> gcMapRootsButSymbols: f [
    <lisp: ''gc-map-roots-but-symbols!''>
    | i |
    self rootsMap: f.
    i := 0.
    [i < (Memory at: (Lisp at: ''st-roots'') + 8)] whileTrue: [SysRtBase vecSet: (Lisp at: ''st-roots'') i: i x: (f value: (SysRtBase vecGet: (Lisp at: ''st-roots'') i: i)). i := i + 1]
  ]
  SysRtGc class >> gcNoteTime: live [
    <lisp: ''gc-note-time!''>
    | d |
    d := (self gcClock) - (Lisp at: ''gc-t0'').
    Lisp at: ''gc-time-last'' put: d.
    Lisp at: ''gc-time-total'' put: (Lisp at: ''gc-time-total'') + d.
    d > (Lisp at: ''gc-time-max'') ifTrue: [Lisp at: ''gc-time-max'' put: d].
    Lisp at: ''gc-bytes-total'' put: (Lisp at: ''gc-bytes-total'') + live.
    Lisp at: ''gc-live-last'' put: live.
    self weakNotify.
    ^self lowSpaceNotify
  ]
  SysRtGc class >> gc [
    <lisp: ''gc!''>
    Lisp at: ''gc-t0'' put: (self gcClock).
    Lisp at: ''gc-pt-full'' put: (Lisp call: ''instr-count'').
    self gcFinishCycle.
    self gcMinorInner: 2.
    self gcStartCycle.
    self gcFinishCycle.
    Lisp at: ''gc-count'' put: (Lisp at: ''gc-count'') + 1.
    self gcNoteTime: ((Lisp at: ''sth-end'') - (Lisp at: ''sth-base'')) - (self oldFreeBytes).
    self gcAfter.
    Lisp at: ''gc-trigger'' put: ((Lisp at: ''gc-eager'') ifTrue: [(Lisp at: ''sth-end'')] ifFalse: [self max: (Lisp at: ''gc-want'') + (2 * ((Lisp at: ''nur-hi'') - (Lisp at: ''nur-lo''))) b: ((self oldFreeBytes) quo: 2)]).
    self gcPause: 4 t0: (Lisp at: ''gc-pt-full'').
    ^(Lisp at: ''gc-count'')
  ]
  SysRtGc class >> gcAfter [
    <lisp: ''gc-after!''>
    | bc |
    Lisp call: ''mc-flush!''.
    Lisp at: ''gc-want'' put: (Lisp at: ''gc-reserve'').
    (self oldFreeBytes) < (Lisp at: ''gc-reserve'') ifTrue: [Lisp at: ''gc-want'' put: ((self oldFreeBytes) quo: 2)].
    "(ip-code sur les octets de la méthode avant la collecte : une instruction à part, op-h-jit après une
      sortie d''une traduction, op-h-step ; ses opérandes viennent ensuite, après le gc-check! de l''envoi ou
      du bloc : ctx-cache! les ferait lire dans le piège du JIT ou du pas à pas, 255 255, un sélecteur et un
      nombre d''arguments absurdes, #440 ; le piège des versions défaites est gardé)"
    ((Lisp at: ''ip-ctx'') as: ''Word'') ifTrue: [
      bc := ((Lisp at: ''ip-code'') ~= (Lisp at: ''stjit-trap'')) and: [((Lisp at: ''ip-code'') ~= (Lisp at: ''step-trap'')) and: [(Lisp at: ''ip-code'') ~= (Lisp at: ''opt-dead-trap'')]].
      Lisp call: ''ctx-cache!''.
      (bc and: [((Lisp at: ''ip-code'') = (Lisp at: ''stjit-trap'')) or: [(Lisp at: ''ip-code'') = (Lisp at: ''step-trap'')]]) ifTrue: [
        Lisp at: ''ip-code'' put: (self oopAt: (self oopAt: ((Lisp at: ''ip-ctx'') as: ''Word'') i: self cMethod) i: self mCode) + 24].
      ^0].
    ^0
  ]
  SysRtGc class >> gcCheckSlow [
    <lisp: ''gc-check-slow!''>
    | t0 |
    Lisp call: ''alloc-attribute!''.
    Lisp call: ''alloc-check!''.
    t0 := Lisp call: ''instr-count''.
    (Lisp at: ''prof-on'') ifTrue: [Lisp call: ''prof-gc-check!''] ifFalse: [self gcCheckSlowRun].
    ^self gcWorkNote: t0
  ]
  SysRtGc class >> gcEnsureSlow: bytes [
    <lisp: ''gc-ensure-slow!''>
    | t0 |
    Lisp call: ''alloc-attribute!''.
    Lisp call: ''alloc-check!''.
    t0 := Lisp call: ''instr-count''.
    (Lisp at: ''prof-on'') ifTrue: [Lisp call: ''prof-gc-ensure!'' with: bytes] ifFalse: [self gcEnsureSlowRun: bytes].
    ^self gcWorkNote: t0
  ]
  SysRtGc class >> gcWorkNote: t0 [
    <lisp: ''gc-work-note!''>
    | d w v x |
    self lowSpaceNotify.
    self gcPause: 0 t0: t0.
    d := (Lisp call: ''instr-count'') - t0.
    Lisp at: ''gc-work-total'' put: (Lisp at: ''gc-work-total'') + d.
    (((Lisp at: ''ip-proc'') as: ''Word'') ~= 0 and: [(self oopSize: ((Lisp at: ''ip-proc'') as: ''Word'')) > (Lisp at: ''proc-gcwork'')]) ifTrue: [w := self oopAt: ((Lisp at: ''ip-proc'') as: ''Word'') i: (Lisp at: ''proc-gcwork''). v := self oopAt: ((Lisp at: ''ip-proc'') as: ''Word'') i: (Lisp at: ''proc-vat''). self oopAtPut: ((Lisp at: ''ip-proc'') as: ''Word'') i: (Lisp at: ''proc-gcwork'') v: (self stInt: ((self isInt: w) ifTrue: [self intVal: w] ifFalse: [0]) + d). ((self isPtr: v) and: [(v ~= (Lisp at: ''st-nil'')) and: [((self oopFmt: v) = self fmtPtr) and: [(self oopSize: v) > self vatGcwork]]]) ifTrue: [x := self oopAt: v i: self vatGcwork. ^self oopAtPut: v i: self vatGcwork v: (self stInt: ((self isInt: x) ifTrue: [self intVal: x] ifFalse: [0]) + d)]. ^0].
    ^0
  ]
  SysRtGc class >> gcCheckSlowRun [
    <lisp: ''gc-check-slow-run!''>
    ((Lisp at: ''gc-reserve-due'') and: [(Lisp at: ''om-free'') <= ((Lisp at: ''eden-end'') - (((Lisp at: ''eden-end'') - (Lisp at: ''eden-base'')) quo: 16))]) ifTrue: [^self gcReserveRun].
    ^self gcCheckSlowRunEden
  ]
  SysRtGc class >> gcCheckSlowRunEden [
    <lisp: ''gc-check-slow-run-eden!''>
    (Lisp at: ''gc-reserve-due'') ifTrue: [Lisp at: ''gc-reserve-due'' put: 0. self gcSetMark].
    (self oldFreeBytes) < ((Lisp at: ''gc-want'') + ((Lisp at: ''nur-hi'') - (Lisp at: ''nur-lo''))) ifTrue: [(self heapGrow: ((((Lisp at: ''gc-want'') + ((Lisp at: ''nur-hi'') - (Lisp at: ''nur-lo''))) - (self oldFreeBytes)) + (((Lisp at: ''sth-end'') - (Lisp at: ''sth-base'')) quo: 8)) + (4 * ((Lisp at: ''nur-hi'') - (Lisp at: ''nur-lo'')))) ifTrue: [(Lisp at: ''gc-phase'') ~= 0 ifTrue: [self gcIncrementalWork]]].
    ((self oldFreeBytes) < ((Lisp at: ''gc-want'') + ((Lisp at: ''nur-hi'') - (Lisp at: ''nur-lo''))) or: [self isGcFragmented]) ifTrue: [(self oldFreeBytes) < ((Lisp at: ''gc-want'') + ((Lisp at: ''nur-hi'') - (Lisp at: ''nur-lo''))) ifTrue: [self gcFinishCycle. (self oldFreeBytes) < ((Lisp at: ''gc-want'') + ((Lisp at: ''nur-hi'') - (Lisp at: ''nur-lo''))) ifTrue: [self gc] ifFalse: [self gcMinor]]. (self isGcFragmented) ifTrue: [^self gcCompactOld]. ^0].
    self gcMinor.
    ^self gcIncrementalWork
  ]
  SysRtGc class >> isGcFragmented [
    <lisp: ''gc-fragmented?''>
    ^(Lisp at: ''gc-phase'') = 0 and: [(((Lisp at: ''ol-limit'') - (Lisp at: ''ol-free'')) < ((Lisp at: ''young-max'') + 24)) and: [((self oldFreeBytes) >= ((Lisp at: ''gc-want'') + ((Lisp at: ''nur-hi'') - (Lisp at: ''nur-lo'')))) and: [(self flLargest) < ((Lisp at: ''young-max'') + 24)]]]
  ]
  SysRtGc class >> gcEnsure: bytes [
    <lisp: ''gc-ensure!''>
    bytes > (Lisp at: ''young-max'') ifTrue: [self gcReserveCheck: bytes].
    (((Lisp at: ''om-free'') + bytes) > (Lisp at: ''om-limit'') or: [bytes > (Lisp at: ''young-max'') and: [((Lisp at: ''ol-limit'') - (Lisp at: ''ol-free'')) < bytes]]) ifTrue: [^self gcEnsureSlow: bytes].
    ^0
  ]
  SysRtGc class >> gcReserveCheck: bytes [
    <lisp: ''gc-reserve-check!''>
    Lisp at: ''gc-reserve-spent'' put: (Lisp at: ''gc-reserve-spent'') + bytes.
    ((Lisp at: ''gc-phase'') ~= 0 and: [((Lisp at: ''gc-reserve-spent'') >= ((Lisp at: ''gc-want'') + ((Lisp at: ''nur-hi'') - (Lisp at: ''nur-lo'')))) and: [((self oldFreeBytes) - bytes) < (2 * ((Lisp at: ''gc-want'') + ((Lisp at: ''nur-hi'') - (Lisp at: ''nur-lo''))))]]) ifTrue: [Lisp at: ''gc-reserve-due'' put: 1. Lisp at: ''om-mark'' put: 0. ^0].
    ^0
  ]
  SysRtGc class >> gcReserveRun [
    <lisp: ''gc-reserve-run!''>
    Lisp at: ''gc-reserve-due'' put: 0.
    Lisp at: ''gc-reserve-spent'' put: 0.
    self gcSetMark.
    ((Lisp at: ''gc-phase'') ~= 0 and: [(self oldFreeBytes) < (2 * ((Lisp at: ''gc-want'') + ((Lisp at: ''nur-hi'') - (Lisp at: ''nur-lo''))))]) ifTrue: [^self gcFinishCycle].
    ^0
  ]
  SysRtGc class >> gcEnsureBounded: bytes [
    <lisp: ''gc-ensure-bounded!''>
    Lisp at: ''gc-bounded'' put: 1.
    Lisp at: ''gc-ensure-ok'' put: ((bytes > (Lisp at: ''young-max'') and: [((Lisp at: ''low-space-spare-on'')) and: [(((self oldFreeBytes) + ((Lisp at: ''sth-max'') - (Lisp at: ''sth-end''))) - (self lowSpaceSpareSize)) < bytes]]) ifTrue: [0] ifFalse: [1]).
    (Lisp at: ''gc-ensure-ok'') ifTrue: [self gcEnsure: bytes].
    Lisp at: ''gc-bounded'' put: 0.
    ((Lisp at: ''gc-ensure-ok'') and: [(bytes > (Lisp at: ''young-max'')) and: [((Lisp at: ''ol-limit'') - (Lisp at: ''ol-free'')) < bytes]]) ifTrue: [Lisp at: ''gc-ensure-ok'' put: 0].
    (Lisp at: ''gc-ensure-ok'') ifTrue: [((Lisp at: ''gc-alloc-retries'') and: [((Lisp at: ''ip-proc'') as: ''Word'') = 0 or: [(self intVal: (self oopAt: ((Lisp at: ''ip-proc'') as: ''Word'') i: 4)) = (Lisp at: ''gc-alloc-seq'')]]) ifTrue: [Lisp at: ''gc-alloc-retries'' put: 0]. ^1].
    Lisp at: ''gc-ensure-ok'' put: 1.
    Lisp at: ''gc-alloc-failed'' put: 1.
    ^0
  ]
  SysRtGc class >> gcAllocRetry [
    <lisp: ''gc-alloc-retry!''>
    | f |
    f := (Lisp at: ''gc-alloc-failed'').
    Lisp at: ''gc-alloc-failed'' put: 0.
    Lisp at: ''gc-alloc-seq'' put: (((Lisp at: ''ip-proc'') as: ''Word'') ifTrue: [self intVal: (self oopAt: ((Lisp at: ''ip-proc'') as: ''Word'') i: 4)] ifFalse: [0]).
    (f and: [(Lisp at: ''gc-alloc-retries'') < 2 or: [(Lisp at: ''gc-alloc-retries'') = 2 and: [self lowSpaceSpareTake]]]) ifTrue: [(Lisp at: ''gc-alloc-retries'') = 2 ifTrue: [self lowSpaceNotify]. Lisp at: ''gc-alloc-retries'' put: (Lisp at: ''gc-alloc-retries'') + 1. ^1].
    (f and: [(Lisp at: ''gc-alloc-retries'') < 4]) ifTrue: [Lisp at: ''gc-alloc-retries'' put: 4. ^2].
    Lisp at: ''gc-alloc-retries'' put: 0.
    f ifTrue: [^-1].
    ^0
  ]
  SysRtGc class >> gcPromoteRoom [
    <lisp: ''gc-promote-room!''>
    | need |
    need := (Lisp at: ''gc-want'') + ((Lisp at: ''nur-hi'') - (Lisp at: ''nur-lo'')).
    (self oldFreeBytes) < need ifTrue: [self heapGrow: need - (self oldFreeBytes)].
    (self isGcFragmented) ifTrue: [self heapGrow: (Lisp at: ''young-max'') + 24].
    ^(self oldFreeBytes) >= ((Lisp at: ''nur-hi'') - (Lisp at: ''nur-lo'')) and: [(self isGcFragmented) not]
  ]
  SysRtGc class >> gcBigRoom: bytes [
    <lisp: ''gc-big-room!''>
    "le travail incrémental peut finir par une collecte mineure (remarquage) : sans place pour la
     promotion (tas au maximum et fragmenté), elle serait fatale ; le repli de l''appelant (collecte
     complète puis compactage) s''en charge"
    (self gcPromoteRoom) ifFalse: [^0].
    ((Lisp at: ''by-n'') and: [((Lisp at: ''gc-phase'') = 0) and: [((Lisp at: ''by-bytes'') >= (self max: (Lisp at: ''by-threshold'') b: (Lisp at: ''eden-end'') - (Lisp at: ''eden-base''))) and: [(self oldFreeBytes) >= (((Lisp at: ''om-free'') - (Lisp at: ''eden-base'')) + ((Lisp at: ''surv-free'') - (Lisp at: ''surv-from'')))]]]) ifTrue: [self gcMinor. (((Lisp at: ''ol-limit'') - (Lisp at: ''ol-free'')) >= bytes or: [self oldRefill: bytes]) ifTrue: [^1]].
    (Lisp at: ''gc-phase'') = 0 ifTrue: [self gcStartCycle] ifFalse: [self gcIncrementalWork].
    (((Lisp at: ''ol-limit'') - (Lisp at: ''ol-free'')) >= bytes or: [self oldRefill: bytes]) ifTrue: [^1].
    ((self heapGrow: bytes) and: [self oldRefill: bytes]) ifTrue: [^1].
    ^0
  ]
  SysRtGc class >> gcEnsureSlowRun: bytes [
    <lisp: ''gc-ensure-slow-run!''>
    (bytes <= ((Lisp at: ''eden-end'') - (Lisp at: ''eden-base'')) and: [((Lisp at: ''om-free'') + bytes) > (Lisp at: ''om-limit'')]) ifTrue: [(self gcPromoteRoom) ifTrue: [self gcMinor. self gcIncrementalWork] ifFalse: [(Lisp at: ''gc-bounded'') ifTrue: [Lisp at: ''gc-ensure-ok'' put: 0] ifFalse: [self gcCheckSlow]]].
    ((Lisp at: ''gc-ensure-ok'') and: [(bytes > (Lisp at: ''young-max'')) and: [(((Lisp at: ''ol-limit'') - (Lisp at: ''ol-free'')) < bytes) and: [((self oldRefill: bytes) = 0) and: [(self gcBigRoom: bytes) = 0]]]]) ifTrue: [(Lisp at: ''gc-bounded'') ifTrue: [Lisp at: ''gc-ensure-ok'' put: 0. ^0]. self gc. ((self oldRefill: bytes) = 0 and: [(self oldFreeBytes) >= bytes]) ifTrue: [self gcCompactOld. ((Lisp at: ''ol-limit'') - (Lisp at: ''ol-free'')) < bytes ifTrue: [^self oldRefill: bytes]. ^0]. ^0].
    ^0
  ]
  SysRtGc class >> heapVerify [
    <lisp: ''heap-verify''>
    | starts o bad free k kind i n v b |
    self gcFinishCycle.
    starts := SysRtBase hashNew: 0.
    o := (Lisp at: ''sth-base'').
    bad := 0.
    free := 0.
    k := 0.
    [o < (Lisp at: ''sth-end'')] whileTrue: [kind := self hpKind: o rs: (Lisp at: ''ol-free'') re: (Lisp at: ''ol-limit''). (kind ~= 0 and: [(Memory at: o) ~= 1]) ifTrue: [SysRtBase hashPut: starts k: o v: 1]. (kind ~= 0 and: [(Memory at: o + 16) bitAnd: self metaMark]) ifTrue: [Sys print: -3. Sys print: o. bad := bad + 1]. o := (Lisp at: ''hp-next'')].
    o ~= (Lisp at: ''sth-end'') ifTrue: [Sys print: -2. Sys print: o - (Lisp at: ''sth-end''). bad := bad + 1].
    o := (Lisp at: ''sth-base'').
    [o < (Lisp at: ''perm-hi'')] whileTrue: [(self isPermEscapes: o) ifTrue: [Sys print: -4. Sys print: o. bad := bad + 1]. o := self heapNext: o].
    o := self edenFirst.
    [o and: [o >= (Lisp at: ''nur-lo'')]] whileTrue: [SysRtBase hashPut: starts k: o v: 1. o := self heapAfter: o].
    o := self heapFirst.
    [o] whileTrue: [i := 0. n := (self oopFmt: o) = self fmtPtr ifTrue: [self oopSize: o] ifFalse: [0]. ((Memory at: o) ~= 0 and: [(((Memory at: o + 16) bitAnd: self metaReplaced) not) and: [(SysRtBase hashHas: starts k: (Memory at: o)) not]]) ifTrue: [Sys print: -1. Sys print: o. Sys print: (Memory at: o). bad := bad + 1]. [i < n] whileTrue: [v := self oopAt: o i: i. ((self isPtr: v) and: [(SysRtBase hashHas: starts k: v) not]) ifTrue: [Sys print: o. Sys print: i. Sys print: v. bad := bad + 1] ifFalse: [((Lisp at: ''fwd-live'') not and: [(((Memory at: o + 16) bitAnd: self metaReplaced) not) and: [self isFwdReplaced: v]]) ifTrue: [Sys print: -8. Sys print: o. Sys print: i. bad := bad + 1]]. i := i + 1]. (o < (Lisp at: ''nur-lo'') and: [((Lisp at: ''rs-overflow'') not) and: [((self isGcHasYoung: o) or: [o = ((Lisp at: ''ip-ctx'') as: ''Word'') and: [self isGcCtx: o]]) and: [(self isRemembered: o) not]]]) ifTrue: [Sys print: -6. Sys print: o. bad := bad + 1]. (o < (Lisp at: ''nur-lo'') and: [((Lisp at: ''rs-overflow'') not) and: [self isCtMissing: o]]) ifTrue: [Sys print: -7. Sys print: o. bad := bad + 1]. o := self heapAfter: o].
    [k < self flNbins] whileTrue: [b := self flHead: k. [b] whileTrue: [(self oopFmt: b) ~= self fmtFree ifTrue: [Sys print: -4. Sys print: b. bad := bad + 1]. free := free + (8 * (3 + (self oopSize: b))). b := Memory at: b]. k := k + 1].
    free ~= (Lisp at: ''fl-total'') ifTrue: [Sys print: -5. Sys print: free - (Lisp at: ''fl-total''). bad := bad + 1].
    "(la table des débuts d''objets, une case par objet : 16 Mo pour le tas des harnais, rendue ; perdue à
      chaque appel avant, Fuzz heapCheck après chaque entrée finissait en trap 2, #440)"
    SysRtBase free: (Memory at: starts). SysRtBase free: (Memory at: starts + 8). SysRtBase free: (Memory at: starts + 40). SysRtBase free: starts.
    ^bad
  ]
  SysRtGc class >> gcVerifyRemembered [
    <lisp: ''gc-verify-remembered!''>
    Sys op: 89 p1: 0 l1: 1 p2: 0 l2: 0.
    self gcVerifyScan.
    ^Sys op: 89 p1: 0 l1: 0 p2: 0 l2: 0
  ]
  SysRtGc class >> gcVerifyScan [
    <lisp: ''gc-verify-scan!''>
    | o bad i n |
    (Lisp at: ''rs-overflow'') not ifTrue: [o := self oldSkip: (Lisp at: ''sth-base''). bad := 0. [o] whileTrue: [((Lisp at: ''gc-phase'') = 2 and: [(o >= (Lisp at: ''sw-pos'') and: [((Memory at: o + 16) bitAnd: self metaMark) not]) or: [(Lisp at: ''sw-run'') and: [(o >= (Lisp at: ''sw-run'')) and: [o < (Lisp at: ''sw-pos'')]]]]) not ifTrue: [((self isGcHasYoung: o) and: [(self isRemembered: o) not]) ifTrue: [bad := bad + 1. Lisp call: ''st-puts'' with: ''GC : barrière manquante, objet de classe ''. self gcVerifyName: (Memory at: o). Lisp call: ''st-puts'' with: '' ; champs jeunes :''. i := 0. n := (self oopFmt: o) = self fmtPtr ifTrue: [self oopSize: o] ifFalse: [0]. (self isYoung: (Memory at: o)) ifTrue: [Lisp call: ''st-puts'' with: '' classe'']. [i < n] whileTrue: [(self isYoung: (self oopAt: o i: i)) ifTrue: [Lisp call: ''st-putc'' with: 32. self gcPutInt: i]. i := i + 1]. Lisp call: ''st-putc'' with: 10]. (self isCtMissing: o) ifTrue: [bad := bad + 1. Lisp call: ''st-puts'' with: ''GC : carte non marquée, objet de classe ''. self gcVerifyName: (Memory at: o). Lisp call: ''st-putc'' with: 10]. (o = ((Lisp at: ''ip-ctx'') as: ''Word'') and: [(self isGcCtx: o) and: [(self isRemembered: o) not]]) ifTrue: [bad := bad + 1. Lisp call: ''st-puts'' with: ''GC : contexte actif non mémorisé''. Lisp call: ''st-putc'' with: 10]. (o < (Lisp at: ''perm-hi'') and: [self isPermEscapes: o]) ifTrue: [bad := bad + 1. Lisp call: ''st-puts'' with: ''GC : objet du segment commun non noté, de classe ''. self gcVerifyName: (Memory at: o). Lisp call: ''st-putc'' with: 10]]. o := self oldSkip: (self heapNext: o)]. bad > 0 ifTrue: [Sys trap: 9. ^0]. ^0].
    ^0
  ]
  SysRtGc class >> gcVerifyName: c [
    <lisp: ''gc-verify-name!''>
    ((self isPtr: c) and: [(self isHeapContains: c) and: [Lisp call: ''bytes-obj?'' with: (self oopAt: c i: self clsName)]]) ifTrue: [^Lisp call: ''st-puts'' with: (Lisp call: ''oop-cstr'' with: (self oopAt: c i: self clsName))].
    ^Lisp call: ''st-puts'' with: ''?''
  ]
  SysRtGc class >> gcPutInt: n [
    <lisp: ''gc-put-int!''>
    (Lisp at: ''gc-sb'') = 0 ifTrue: [Lisp at: ''gc-sb'' put: (SysRtBase sbNew)].
    SysRtBase sbReset: (Lisp at: ''gc-sb'').
    SysRtBase sbInt: (Lisp at: ''gc-sb'') n: n.
    ^Lisp call: ''st-puts'' with: (SysRtBase sbStr: (Lisp at: ''gc-sb''))
  ]
  SysRtGc class >> methPrim: m [
    <inline>
    ^self intVal: (self oopAt: m i: 7)
  ]
  SysRtGc class >> isFrozen: o [
    <inline>
    ^(self isPtr: o) and: [(Memory at: o + 16) bitAnd: 8]
  ]
  SysRtGc class >> methCode: m [
    <inline>
    ^self oopAt: m i: 4
  ]
  SysRtGc class >> methOwner: m [
    <inline>
    ^self oopAt: m i: 6
  ]
  SysRtGc class >> argSlot: argc i: i [
    <inline>
    ^(Lisp at: ''ip-sp'') - ((argc - i) + 1)
  ]
  SysRtGc class >> push: v [
    self ctxAtPut: ((Lisp at: ''ip-ctx'') as: ''Word'') i: (Lisp at: ''ip-sp'') v: v.
    Lisp at: ''ip-sp'' put: (Lisp at: ''ip-sp'') + 1
  ]
  SysRtGc class >> barrier: o [
    <inline>
    ^((Memory at: o + 16) bitAnd: 72) ifTrue: [Lisp call: ''barrier-hit!'' with: o] ifFalse: [0]
  ]
  SysRtGc class >> oopSize: o [
    <inline>
    ^(Memory at: o + 16) >> 8
  ]
  SysRtGc class >> methNargs: m [
    <inline>
    ^self intVal: (self oopAt: m i: 0)
  ]
  SysRtGc class >> methNtemps: m [
    <inline>
    ^self intVal: (self oopAt: m i: 1)
  ]
  SysRtGc class >> isYoung: v [
    <inline>
    ^(v >= (Lisp at: ''nur-lo'')) and: [(v < (Lisp at: ''nur-hi'')) and: [self isPtr: v]]
  ]
  SysRtGc class >> oopClass: o [
    <inline>
    ^(o bitAnd: 3) = 0 ifTrue: [(Memory at: o)] ifFalse: [(o bitAnd: 1) = 1 ifTrue: [(Lisp at: ''cls-smallint'') as: ''Word''] ifFalse: [(Lisp at: ''cls-smallfloat'') as: ''Word'']]
  ]
  SysRtGc class >> oopByteAtPut: o i: i v: v [
    <inline>
    ^Memory u8At: (o + 24) + i put: v
  ]
  SysRtGc class >> methStack: m [
    <inline>
    ^self intVal: (self oopAt: m i: 2)
  ]
  SysRtGc class >> isFitsInt: r [
    <inline>
    ^((r << 1) >> 1) = r
  ]
  SysRtGc class >> isImm: o [
    <inline>
    ^o bitAnd: 3
  ]
  SysRtGc class >> oopFmt: o [
    <inline>
    ^(Memory at: o + 16) bitAnd: 3
  ]
  SysRtGc class >> oopAt: o i: i [
    <inline>
    ^Memory at: o + ((i + 3) * 8)
  ]
  SysRtGc class >> methLits: m [
    <inline>
    ^self oopAt: m i: 3
  ]
  SysRtGc class >> oopAtPut: o i: i v: v [
    <inline>
    <barrier>
    | p |
    p := o + (24 + (8 * i)).
    Memory at: p put: v.
    ^Lisp call: ''wb-at!'' with: o with: p with: v
  ]
  SysRtGc class >> fwd: v [
    <inline>
    ^(Lisp at: ''fwd-live'') ifTrue: [(Lisp call: ''fwd-chase'' with: v) as: ''Word''] ifFalse: [v]
  ]
  SysRtGc class >> stBool: b [
    <inline>
    ^b ifTrue: [(Lisp at: ''st-true'') as: ''Word''] ifFalse: [(Lisp at: ''st-false'') as: ''Word'']
  ]
  SysRtGc class >> isPtr: o [
    <inline>
    ^(o bitAnd: 3) not
  ]
  SysRtGc class >> isInt: o [
    <inline>
    ^o bitAnd: 1
  ]
  SysRtGc class >> oopByteAt: o i: i [
    <inline>
    ^Memory u8At: (o + 24) + i
  ]
  SysRtGc class >> ctxAtPut: o i: i v: v [
    <inline>
    <barrier>
    ^Memory at: o + ((i + 3) * 8) put: v
  ]
  SysRtGc class >> methSel: m [
    <inline>
    ^self oopAt: m i: 5
  ]
  SysRtGc class >> max: a b: b [
    <inline>
    ^a > b ifTrue: [a] ifFalse: [b]
  ]
  SysRtGc class >> isFwdReplaced: v [
    <inline>
    ^(self isPtr: v) and: [(Memory at: v + 16) bitAnd: 32]
  ]
  SysRtGc class >> intVal: o [
    <inline>
    ^o >> 1
  ]
  SysRtGc class >> arg: argc i: i [
    <inline>
    ^self oopAt: ((Lisp at: ''ip-ctx'') as: ''Word'') i: (self argSlot: argc i: i)
  ]
  SysRtGc class >> min: a b: b [
    <inline>
    ^a < b ifTrue: [a] ifFalse: [b]
  ]
  SysRtGc class >> isFloat: o [
    <inline>
    ^(o bitAnd: 7) = 2
  ]
  SysRtGc class >> stInt: n [
    <inline>
    ^(n << 1) bitOr: 1
  ]
  SysRtGc class >> primReturn: argc v: v [
    <inline>
    Lisp at: ''ip-sp'' put: (Lisp at: ''ip-sp'') - (argc + 1).
    self push: v.
    ^1
  ]
  SysRtGc class >> ctMin [ <constant> ^256 ]
  SysRtGc class >> fmtFree [ <constant> ^3 ]
  SysRtGc class >> flNbins [ <constant> ^40 ]
  SysRtGc class >> gcGoalFactor [ <constant> ^4 ]
  SysRtGc class >> gcPauseKinds [ <constant> ^7 ]
  SysRtGc class >> regionMin [ <constant> ^65536 ]
  SysRtGc class >> fmtPtr [ <constant> ^0 ]
  SysRtGc class >> metaMark [ <constant> ^16 ]
  SysRtGc class >> metaReplaced [ <constant> ^32 ]
  SysRtGc class >> gcMarkChunk [ <constant> ^4096 ]
  SysRtGc class >> metaEscaped [ <constant> ^128 ]
  SysRtGc class >> cMethod [ <constant> ^3 ]
  SysRtGc class >> mCode [ <constant> ^4 ]
  SysRtGc class >> gcFullMarkBudget [ <constant> ^2500 ]
  SysRtGc class >> gcFullSweepBudget [ <constant> ^524288 ]
  SysRtGc class >> clsName [ <constant> ^4 ]
  SysRtGc class >> vatGcwork [ <constant> ^12 ]
  SysRtGc class >> probeGcMove: _obj _old: _old [
    <lisp: ''probe-gc-move!''>
    <noinline>
    "point de sonde (16-probes.lisp) : appelé, jamais inliné ; une sonde change son entrée en saut"
    ^0
  ]

]' ]
  "16-probes.lisp, 33-proxy.lisp et 56-lispmirror.lisp : journal des sondes, mandataires (interception des envois, gestionnaires, cœurs), miroir du Lisp (fonctions, globales, structures, pile, traces, compilation à chaud) ; étape 8 (#308) ; restent en Lisp les trois points de sonde (une sonde change leur entrée en saut vers son module) et lm-sys-env, lm-sys-install (accesseurs de structure)"
  SysRuntime class >> miscSource [ ^'SysModule subclass: SysRtMisc [
  SysRtMisc class >> probeRecord: id a: a b: b c: c d: d [
    <lisp: ''probe-record!''>
    | p |
    p := (Lisp at: ''probe-buf'') + ((8 * self probeWidth) * ((Lisp at: ''probe-count'') bitAnd: (self probeCap - 1))).
    Memory at: p put: id.
    Memory at: p + 8 put: a.
    Memory at: p + 16 put: b.
    Memory at: p + 24 put: c.
    Memory at: p + 32 put: d.
    Lisp at: ''probe-count'' put: (Lisp at: ''probe-count'') + 1
  ]
  SysRtMisc class >> probeRefusal: ctx meta: meta [
    <lisp: ''probe-refusal''>
    (meta bitAnd: self metaEscaped) ifTrue: [^1].
    (Lisp at: ''step-proc'') ~= 0 ifTrue: [^2].
    (Memory at: ctx) ~= (Lisp at: ''cls-context'') ifTrue: [^3].
    (ctx < (Lisp at: ''nur-lo'') or: [ctx >= (Lisp at: ''nur-hi'')]) ifTrue: [^4].
    ^5
  ]
  SysRtMisc class >> proxyClass [
    <lisp: ''proxy-class''>
    <returns: ''Oop''>
    (Lisp at: ''cls-proxy'') = 0 ifTrue: [Lisp at: ''cls-proxy'' put: (Lisp call: ''find-class'' with: ''Proxy'')].
    ^(Lisp at: ''cls-proxy'')
  ]
  SysRtMisc class >> isProxy: o [
    <lisp: ''proxy?''>
    <arg: #o type: ''Oop''>
    ^(Lisp at: ''cls-proxy'') ~= 0 and: [(self isPtr: o) and: [(self oopClass: o) = (Lisp at: ''cls-proxy'')]]
  ]
  SysRtMisc class >> primFailed: argc [
    <lisp: ''prim-failed!''>
    ((Lisp at: ''cls-proxy'') ~= 0 and: [(self proxyUnwrapArgs: argc) and: [Lisp call: ''do-prim!'' with: (self methPrim: (Lisp at: ''prim-method'')) with: argc]]) ifTrue: [^0].
    ^Lisp call: ''activate!'' with: (Lisp at: ''prim-method'') with: argc with: (Lisp at: ''st-nil'')
  ]
  SysRtMisc class >> proxyUnwrapArgs: argc [
    <lisp: ''proxy-unwrap-args!''>
    | k changed v n |
    k := 1.
    changed := 0.
    [k <= argc] whileTrue: [v := self arg: argc i: k. n := 0. [(self isProxy: v) and: [((self oopAt: v i: (Lisp at: ''proxy-unwrap'')) = (Lisp at: ''st-true'')) and: [n < 1000]]] whileTrue: [v := self oopAt: v i: (Lisp at: ''proxy-target''). n := n + 1]. n ifTrue: [self ctxAtPut: (Lisp at: ''ip-ctx'') i: (self argSlot: argc i: k) v: v. changed := 1]. k := k + 1].
    ^changed
  ]
  SysRtMisc class >> proxyInterceptSelector: argc [
    <lisp: ''proxy-intercept-selector''>
    <returns: ''Oop''>
    | a ch |
    (Lisp at: ''proxy-sels'') = 0 ifTrue: [a := Lisp call: ''array-new'' with: 13. ch := Lisp call: ''find-class'' with: ''CoreHandler''. Lisp at: ''proxy-sels'' put: a. self oopAtPut: a i: 0 v: (Lisp call: ''st-symbol'' with: ''proxy:target:send:''). self oopAtPut: a i: 1 v: (Lisp call: ''st-symbol'' with: ''proxy:target:send:with:''). self oopAtPut: a i: 2 v: (Lisp call: ''st-symbol'' with: ''proxy:target:send:with:with:''). self oopAtPut: a i: 3 v: (Lisp call: ''st-symbol'' with: ''proxy:target:send:with:with:with:''). self oopAtPut: a i: 4 v: (Lisp call: ''st-symbol'' with: ''proxy:target:send:withArguments:''). self oopAtPut: a i: 5 v: (ch = 0 ifTrue: [(Lisp at: ''st-nil'')] ifFalse: [ch]). self oopAtPut: a i: 6 v: (Lisp call: ''st-symbol'' with: ''identityHash''). self oopAtPut: a i: 7 v: (Lisp call: ''st-symbol'' with: ''~~''). self oopAtPut: a i: 8 v: (Lisp call: ''st-symbol'' with: ''perform:''). self oopAtPut: a i: 9 v: (Lisp call: ''st-symbol'' with: ''perform:with:''). self oopAtPut: a i: 10 v: (Lisp call: ''st-symbol'' with: ''perform:with:with:''). self oopAtPut: a i: 11 v: (Lisp call: ''st-symbol'' with: ''perform:with:with:with:''). self oopAtPut: a i: 12 v: (Lisp call: ''st-symbol'' with: ''perform:withArguments:'')].
    ^self oopAt: (Lisp at: ''proxy-sels'') i: (self min: argc b: 4)
  ]
  SysRtMisc class >> isProxyCoreDirect: h sel: sel [
    <lisp: ''proxy-core-direct?''>
    <arg: #h type: ''Oop''>
    <arg: #sel type: ''Oop''>
    | k ok |
    ^(self oopClass: h) = (self oopAt: (Lisp at: ''proxy-sels'') i: 5) and: [k := 6. ok := 1. [ok and: [k <= 12]] whileTrue: [sel = (self oopAt: (Lisp at: ''proxy-sels'') i: k) ifTrue: [ok := 0]. k := k + 1]. ok]
  ]
  SysRtMisc class >> proxySend: sel argc: argc rcv: rcv [
    <lisp: ''proxy-send!''>
    <arg: #rcv type: ''Oop''>
    <arg: #sel type: ''Oop''>
    | h isel |
    h := self oopAt: rcv i: (Lisp at: ''proxy-handler'').
    isel := self proxyInterceptSelector: argc.
    (self isProxyCoreDirect: (self fwd: h) sel: sel) ifTrue: [self ctxAtPut: (Lisp at: ''ip-ctx'') i: (Lisp at: ''ip-sp'') - (argc + 1) v: (self fwd: (self oopAt: rcv i: (Lisp at: ''proxy-target''))). ^Lisp call: ''send!'' with: sel with: argc with: 0].
    ^self proxySendHandler: h isel: isel sel: sel argc: argc rcv: rcv
  ]
  SysRtMisc class >> proxySendHandler: h isel: isel sel: sel argc: argc rcv: rcv [
    <lisp: ''proxy-send-handler!''>
    <arg: #h type: ''Oop''>
    <arg: #sel type: ''Oop''>
    <arg: #rcv type: ''Oop''>
    <arg: #isel type: ''Oop''>
    | m |
    m := Lisp call: ''lookup'' with: (self oopClass: (self fwd: h)) with: isel.
    (m = 0 or: [(m = -1) or: [(self methNargs: m) ~= (3 + (argc > 3 ifTrue: [1] ifFalse: [argc]))]]) ifTrue: [^Lisp call: ''send-dnu-message!'' with: sel with: argc with: rcv].
    argc > 3 ifTrue: [self proxyPackArgs: argc].
    ^self proxyActivate: m sel: sel n: (argc > 3 ifTrue: [1] ifFalse: [argc])
  ]
  SysRtMisc class >> proxyPackArgs: argc [
    <lisp: ''proxy-pack-args!''>
    | a i |
    a := Lisp call: ''array-new'' with: argc.
    i := 0.
    [i < argc] whileTrue: [self ctxAtPut: a i: i v: (self oopAt: (Lisp at: ''ip-ctx'') i: ((Lisp at: ''ip-sp'') - argc) + i). i := i + 1].
    Lisp at: ''ip-sp'' put: (Lisp at: ''ip-sp'') - argc.
    ^self push: a
  ]
  SysRtMisc class >> proxyActivate: m sel: sel n: n [
    <lisp: ''proxy-activate!''>
    <var: #c type: ''Oop''>
    <arg: #sel type: ''Oop''>
    <arg: #m type: ''Oop''>
    | base j nt nn c caNext p j2 |
    (Lisp call: ''prof-counting?'') ifTrue: [Lisp call: ''prof-call!'' with: m].
    base := (Lisp at: ''ip-sp'') - n.
    Lisp at: ''ip-sp'' put: base - 1.
    Lisp call: ''ctx-save!''.
    j := self oopAt: m i: self mJit.
    ((j bitAnd: 1) and: [j > 3]) ifTrue: [self ctxAtPut: m i: self mJit v: j - 2] ifFalse: [j > -1 ifTrue: [Lisp call: ''stjit-count!'' with: m with: j] ifFalse: [(Lisp at: ''opt-threshold'') ifTrue: [Lisp call: ''opt-sample!'' with: m with: j]]].
    nt := (self methNargs: m) + (self methNtemps: m).
    nn := (self cFixed + nt) + (self methStack: m).
    c := (0) as: ''Oop''.
    nn < (Lisp at: ''ctx-free-max'') ifTrue: [c := (Memory at: (Lisp at: ''ctx-free'') + (nn * 8)) as: ''Oop''].
    c ifTrue: [caNext := self oopAt: c i: self cSender. Memory at: (Lisp at: ''ctx-free'') + (nn * 8) put: (caNext = (Lisp at: ''st-nil'') ifTrue: [0] ifFalse: [caNext]). Memory at: c + 16 put: nn << 8. Memory fill: c + (8 * (3 + self cFixed)) words: nn - self cFixed with: (Lisp at: ''st-nil'')] ifFalse: [c := Lisp call: ''oop-alloc'' with: (Lisp at: ''cls-context'') with: self fmtPtr with: nn].
    self ctxAtPut: c i: self cSender v: (Lisp at: ''ip-ctx'').
    self ctxAtPut: c i: self cPc v: (self stInt: 0).
    self ctxAtPut: c i: self cSp v: (self stInt: self cFixed + nt).
    self ctxAtPut: c i: self cMethod v: m.
    p := self oopAt: (Lisp at: ''ip-ctx'') i: base - 1.
    self ctxAtPut: c i: self cRcv v: (self fwd: (self oopAt: p i: (Lisp at: ''proxy-handler''))).
    self ctxAtPut: c i: self cOuter v: (Lisp at: ''st-nil'').
    self ctxAtPut: c i: self cFixed v: p.
    self ctxAtPut: c i: self cFixed + 1 v: (self oopAt: p i: (Lisp at: ''proxy-target'')).
    self ctxAtPut: c i: self cFixed + 2 v: sel.
    n ifTrue: [Memory copyTo: c + (8 * ((3 + self cFixed) + 3)) from: (Lisp at: ''ip-ctx'') + (8 * (3 + base)) count: 8 * n].
    Lisp at: ''ip-ctx'' put: c.
    Lisp at: ''ip-pc'' put: 0.
    Lisp at: ''ip-sp'' put: self cFixed + nt.
    c < (Lisp at: ''nur-lo'') ifTrue: [^Lisp call: ''ctx-cache!''].
    Lisp at: ''ip-code'' put: (self oopAt: m i: self mCode) + 24.
    Lisp at: ''ip-lits'' put: (self oopAt: m i: self mLits).
    j2 := self oopAt: m i: self mJit.
    j2 < -1 ifTrue: [Lisp call: ''stjit-enter!'' with: m] ifFalse: [j2 = -1 ifTrue: [Lisp call: ''opt-dead-enter!'' with: m]].
    ((Lisp call: ''stepping?'') and: [(Lisp at: ''ip-proc'') = (Lisp at: ''step-proc'')]) ifTrue: [Lisp at: ''ip-code'' put: (Lisp at: ''step-trap''). ^0].
    ^0
  ]
  SysRtMisc class >> proxyPrim: n argc: argc [
    <lisp: ''proxy-prim!''>
    | rcv hc p p2 |
    rcv := self arg: argc i: 0.
    n = 361 ifTrue: [hc := Lisp call: ''find-class'' with: ''ProxyHandler''. (argc ~= 3 or: [(rcv ~= (self proxyClass)) or: [(hc = 0) or: [((self isPtr: (self arg: argc i: 2)) not) or: [(Lisp call: ''vf-inherits?'' with: (self oopClass: (self arg: argc i: 2)) with: hc) not]]]]) ifTrue: [^0]. Lisp call: ''gc-ensure!'' with: 56. p := Lisp call: ''oop-alloc'' with: (self proxyClass) with: self fmtPtr with: 3. self ctxAtPut: p i: (Lisp at: ''proxy-target'') v: (self arg: argc i: 1). self ctxAtPut: p i: (Lisp at: ''proxy-handler'') v: (self arg: argc i: 2). self ctxAtPut: p i: (Lisp at: ''proxy-unwrap'') v: (self stBool: (self arg: argc i: 3) = (Lisp at: ''st-true'')). ^self primReturn: argc v: p].
    n = 362 ifTrue: [p2 := self arg: argc i: 1. (argc = 1 and: [(self isProxy: p2) and: [Lisp call: ''fwd-same?'' with: (self oopAt: p2 i: (Lisp at: ''proxy-handler'')) with: rcv]]) ifTrue: [^self primReturn: argc v: (self oopAt: p2 i: (Lisp at: ''proxy-target''))]. ^0].
    n = 363 ifTrue: [(argc = 1 and: [(rcv = (self proxyClass)) and: [self isProxy: (self arg: argc i: 1)]]) ifTrue: [^self primReturn: argc v: (self oopAt: (self arg: argc i: 1) i: (Lisp at: ''proxy-handler''))]. (argc = 2 and: [(rcv = (self proxyClass)) and: [(self isInt: (self arg: argc i: 1)) and: [(self isProxy: (self arg: argc i: 2)) and: [((self intVal: (self arg: argc i: 1)) >= 1) and: [(self intVal: (self arg: argc i: 1)) <= 3]]]]]) ifTrue: [^self primReturn: argc v: (self oopAt: (self arg: argc i: 2) i: (self intVal: (self arg: argc i: 1)) - 1)]. ^0].
    ^(Lisp at: ''prim-unknown'')
  ]
  SysRtMisc class >> lmReset [
    <lisp: ''lm-reset!''>
    (Lisp at: ''lm-sb'') = 0 ifTrue: [Lisp at: ''lm-sb'' put: (SysRtBase sbNew)].
    Memory at: (Lisp at: ''lm-sb'') + 8 put: 0.
    Memory u8At: (Memory at: (Lisp at: ''lm-sb'') + 0) put: 0.
    ^(Lisp at: ''lm-sb'')
  ]
  SysRtMisc class >> lmStrBytes: n [
    <lisp: ''lm-str-bytes''>
    ^40 + n
  ]
  SysRtMisc class >> lmWordBytes [
    <lisp: ''lm-word-bytes''>
    ^64
  ]
  SysRtMisc class >> lmWord: w [
    <lisp: ''lm-word''>
    <returns: ''Oop''>
    (self isFitsInt: w) ifTrue: [^self stInt: w].
    ^Lisp call: ''st-string'' with: (SysRtBase sbStr: (Lisp call: ''dbg-sb-int!'' with: (self lmReset) with: w))
  ]
  SysRtMisc class >> lmCstr: s [
    <lisp: ''lm-cstr''>
    <returns: ''Oop''>
    s ifTrue: [^Lisp call: ''st-string'' with: s].
    ^(Lisp at: ''st-nil'')
  ]
  SysRtMisc class >> lmStrsBytes: v [
    <lisp: ''lm-strs-bytes''>
    | i n |
    i := 0.
    n := 32 + (8 * (Memory at: v + 8)).
    [i < (Memory at: v + 8)] whileTrue: [n := n + (self lmStrBytes: (SysRtBase strlen: (SysRtBase vecGet: v i: i))). i := i + 1].
    ^n
  ]
  SysRtMisc class >> lmStrs: v [
    <lisp: ''lm-strs''>
    <returns: ''Oop''>
    | a i |
    a := Lisp call: ''array-new'' with: (Memory at: v + 8).
    i := 0.
    [i < (Memory at: v + 8)] whileTrue: [self oopAtPut: a i: i v: (Lisp call: ''st-string'' with: (SysRtBase vecGet: v i: i)). i := i + 1].
    ^a
  ]
  SysRtMisc class >> lmFnName: i [
    <lisp: ''lm-fn-name''>
    ^Memory at: (Lisp call: ''dbg-function'' with: i) + 0
  ]
  SysRtMisc class >> lmGlobalName: c [
    <lisp: ''lm-global-name''>
    ^Memory at: (SysRtBase vecGet: (Lisp at: ''dbg-globals'') i: c) + 0
  ]
  SysRtMisc class >> lmNamesBytes: v global: global [
    <lisp: ''lm-names-bytes''>
    | i n |
    i := 0.
    n := 32 + (8 * (Memory at: v + 8)).
    [i < (Memory at: v + 8)] whileTrue: [n := n + (self lmStrBytes: (SysRtBase strlen: (global ifTrue: [self lmGlobalName: (SysRtBase vecGet: v i: i)] ifFalse: [self lmFnName: (SysRtBase vecGet: v i: i)]))). i := i + 1].
    ^n
  ]
  SysRtMisc class >> lmNames: v global: global [
    <lisp: ''lm-names''>
    <returns: ''Oop''>
    | a i |
    a := Lisp call: ''array-new'' with: (Memory at: v + 8).
    i := 0.
    [i < (Memory at: v + 8)] whileTrue: [self oopAtPut: a i: i v: (Lisp call: ''st-string'' with: (global ifTrue: [self lmGlobalName: (SysRtBase vecGet: v i: i)] ifFalse: [self lmFnName: (SysRtBase vecGet: v i: i)])). i := i + 1].
    ^a
  ]
  SysRtMisc class >> lmFileName: k [
    <lisp: ''lm-file-name''>
    ^Memory at: (SysRtBase vecGet: (Lisp at: ''dbg-files'') i: k) + 0
  ]
  SysRtMisc class >> lmIndexAt: ip [
    <lisp: ''lm-index-at''>
    | lo hi r mid |
    lo := 0.
    hi := Memory at: (Lisp at: ''dbg-fns'') + 8.
    r := -1.
    [lo < hi] whileTrue: [mid := (lo + hi) >> 1. (Memory at: (SysRtBase vecGet: (Lisp at: ''dbg-fns'') i: mid) + 8) <= ip ifTrue: [lo := mid + 1] ifFalse: [hi := mid]].
    (lo > 0 and: [ip < (Memory at: (SysRtBase vecGet: (Lisp at: ''dbg-fns'') i: lo - 1) + 16)]) ifTrue: [r := lo - 1].
    ^r
  ]
  SysRtMisc class >> lmIndexNamed: s [
    <lisp: ''lm-index-named''>
    | i r |
    i := (Memory at: (Lisp at: ''dbg-fns'') + 8) - 1.
    r := -1.
    [r < 0 and: [i >= 0]] whileTrue: [(SysRtBase strcmp: (Memory at: (SysRtBase vecGet: (Lisp at: ''dbg-fns'') i: i) + 0) b: s) = 0 ifTrue: [r := i]. i := i - 1].
    ^r
  ]
  SysRtMisc class >> lmFunctionInfo: i [
    <lisp: ''lm-function-info''>
    <returns: ''Oop''>
    | f a |
    f := Lisp call: ''dbg-function'' with: i.
    a := 0.
    Lisp call: ''gc-ensure!'' with: (((((1024 + (self lmStrBytes: (SysRtBase strlen: (Memory at: f + 0)))) + (self lmStrBytes: (SysRtBase strlen: (self lmFileName: (Memory at: f + 40))))) + (self lmStrsBytes: (Memory at: f + 24))) + (self lmStrsBytes: (Memory at: f + 32))) + (self lmNamesBytes: (Memory at: f + 64) global: 0)) + (self lmNamesBytes: (Memory at: f + 72) global: 1).
    a := Lisp call: ''array-new'' with: 10.
    self oopAtPut: a i: 0 v: (Lisp call: ''st-string'' with: (Memory at: f + 0)).
    self oopAtPut: a i: 1 v: (self stInt: (Memory at: f + 8)).
    self oopAtPut: a i: 2 v: (self stInt: (Memory at: f + 16)).
    self oopAtPut: a i: 3 v: (Lisp call: ''st-string'' with: (self lmFileName: (Memory at: f + 40))).
    self oopAtPut: a i: 4 v: (self stInt: (Memory at: f + 48)).
    self oopAtPut: a i: 5 v: (self stInt: (Memory at: f + 56)).
    self oopAtPut: a i: 6 v: (self lmStrs: (Memory at: f + 24)).
    self oopAtPut: a i: 7 v: (self lmStrs: (Memory at: f + 32)).
    self oopAtPut: a i: 8 v: (self lmNames: (Memory at: f + 64) global: 0).
    self oopAtPut: a i: 9 v: (self lmNames: (Memory at: f + 72) global: 1).
    ^a
  ]
  SysRtMisc class >> lmSbString: b [
    <lisp: ''lm-sb-string''>
    <returns: ''Oop''>
    Lisp call: ''gc-ensure!'' with: (self lmStrBytes: (SysRtBase sbLen: b)).
    ^Lisp call: ''st-string'' with: (SysRtBase sbStr: b)
  ]
  SysRtMisc class >> lmGlobalInfo: i [
    <lisp: ''lm-global-info''>
    <returns: ''Oop''>
    | g a |
    g := SysRtBase vecGet: (Lisp at: ''dbg-globals'') i: i.
    a := 0.
    Lisp call: ''gc-ensure!'' with: 512 + (self lmStrBytes: (SysRtBase strlen: (Memory at: g + 0))).
    a := Lisp call: ''array-new'' with: 4.
    self oopAtPut: a i: 0 v: (Lisp call: ''st-string'' with: (Memory at: g + 0)).
    self oopAtPut: a i: 1 v: (self stInt: (Memory at: g + 8)).
    self oopAtPut: a i: 2 v: (self stBool: ((Memory at: g + 16) bitAnd: 1)).
    self oopAtPut: a i: 3 v: (self stBool: ((Memory at: g + 16) bitAnd: 2)).
    ^a
  ]
  SysRtMisc class >> lmTypeInto: b kind: kind [
    <lisp: ''lm-type-into!''>
    | i k c |
    i := 0.
    k := 0.
    c := 0.
    [Memory u8At: (Lisp at: ''lm-type-names'') + i] whileTrue: [c := Memory u8At: (Lisp at: ''lm-type-names'') + i. c = 32 ifTrue: [k := k + 1] ifFalse: [k = kind ifTrue: [SysRtBase sbPutc: b c: c]]. i := i + 1].
    ^b
  ]
  SysRtMisc class >> lmStructInfo: i [
    <lisp: ''lm-struct-info''>
    <returns: ''Oop''>
    | s fields a fa fl j bytes d |
    s := SysRtBase vecGet: (Lisp at: ''dbg-structs'') i: i.
    fields := 0.
    a := 0.
    fa := 0.
    fl := 0.
    j := 0.
    bytes := 1024.
    fields := Memory at: s + 40.
    bytes := (bytes + (self lmStrBytes: (SysRtBase strlen: (Memory at: s + 0)))) + (160 * (Memory at: fields + 8)).
    [j < (Memory at: fields + 8)] whileTrue: [fl := SysRtBase vecGet: fields i: j. bytes := (bytes + (self lmStrBytes: (SysRtBase strlen: (Memory at: fl + 0)))) + ((Memory at: fl + 16) = 7 ifTrue: [self lmStrBytes: (SysRtBase strlen: (Memory at: fl + 24))] ifFalse: [0]). j := j + 1].
    Lisp call: ''gc-ensure!'' with: bytes.
    a := Lisp call: ''array-new'' with: 6.
    self oopAtPut: a i: 0 v: (Lisp call: ''st-string'' with: (Memory at: s + 0)).
    self oopAtPut: a i: 1 v: (self stInt: (Memory at: s + 8)).
    self oopAtPut: a i: 2 v: (self stInt: (Memory at: s + 16)).
    self oopAtPut: a i: 3 v: (Lisp call: ''st-string'' with: (self lmFileName: (Memory at: s + 24))).
    self oopAtPut: a i: 4 v: (self stInt: (Memory at: s + 32)).
    fa := Lisp call: ''array-new'' with: (Memory at: fields + 8).
    self oopAtPut: a i: 5 v: fa.
    j := 0.
    [j < (Memory at: fields + 8)] whileTrue: [fl := SysRtBase vecGet: fields i: j. d := Lisp call: ''array-new'' with: 4. self oopAtPut: d i: 0 v: (Lisp call: ''st-string'' with: (Memory at: fl + 0)). self oopAtPut: d i: 1 v: (self stInt: (Memory at: fl + 8)). self oopAtPut: d i: 2 v: ((Memory at: fl + 16) = 7 ifTrue: [Lisp call: ''st-string'' with: (Memory at: fl + 24)] ifFalse: [Lisp call: ''st-string'' with: (SysRtBase sbStr: (self lmTypeInto: (self lmReset) kind: (Memory at: fl + 16)))]). self oopAtPut: d i: 3 v: (self stBool: (Memory at: fl + 16) = 7). self oopAtPut: fa i: j v: d. j := j + 1].
    ^a
  ]
  SysRtMisc class >> lmFrameVars: f [
    <lisp: ''lm-frame-vars''>
    f ifTrue: [^(Memory at: (Memory at: f + 24) + 8) + (Memory at: (Memory at: f + 32) + 8)].
    ^0
  ]
  SysRtMisc class >> lmVarName: f k: k [
    <lisp: ''lm-var-name''>
    | np |
    np := Memory at: (Memory at: f + 24) + 8.
    k < np ifTrue: [^SysRtBase vecGet: (Memory at: f + 24) i: k].
    ^SysRtBase vecGet: (Memory at: f + 32) i: k - np
  ]
  SysRtMisc class >> lmBacktraceBytes: fp [
    <lisp: ''lm-backtrace-bytes''>
    | n ip cfp more f k src |
    n := 256.
    ip := Lisp call: ''dbg-caller-ip'' with: fp.
    cfp := Lisp call: ''dbg-caller-fp'' with: fp.
    more := 1.
    f := 0.
    k := 0.
    src := 0.
    [more] whileTrue: [f := Lisp call: ''dbg-function-at'' with: ip. src := Lisp call: ''dbg-source-at'' with: ip. n := (n + 128) + (src ifTrue: [self lmStrBytes: (SysRtBase strlen: src)] ifFalse: [0]). k := 0. [k < (self lmFrameVars: f)] whileTrue: [n := ((n + 96) + (self lmWordBytes)) + (self lmStrBytes: (SysRtBase strlen: (self lmVarName: f k: k))). k := k + 1]. cfp < 3 ifTrue: [more := 0] ifFalse: [ip := Lisp call: ''dbg-caller-ip'' with: cfp. cfp := Lisp call: ''dbg-caller-fp'' with: cfp]].
    ^n
  ]
  SysRtMisc class >> lmBacktraceCount: fp [
    <lisp: ''lm-backtrace-count''>
    | n cfp |
    n := 1.
    cfp := Lisp call: ''dbg-caller-fp'' with: fp.
    [cfp >= 3] whileTrue: [n := n + 1. cfp := Lisp call: ''dbg-caller-fp'' with: cfp].
    ^n
  ]
  SysRtMisc class >> lmBacktrace [
    <lisp: ''lm-backtrace''>
    <returns: ''Oop''>
    | fp r i ip cfp limit f np k vars fr v src |
    fp := Memory framePointer.
    r := 0.
    i := 0.
    ip := 0.
    cfp := 0.
    limit := 0.
    f := 0.
    np := 0.
    k := 0.
    vars := 0.
    fr := 0.
    v := 0.
    src := 0.
    Lisp call: ''gc-ensure!'' with: (self lmBacktraceBytes: fp).
    r := Lisp call: ''array-new'' with: (self lmBacktraceCount: fp).
    limit := Lisp call: ''dbg-caller-limit'' with: fp.
    ip := Lisp call: ''dbg-caller-ip'' with: fp.
    cfp := Lisp call: ''dbg-caller-fp'' with: fp.
    [i < (self oopSize: r)] whileTrue: [f := Lisp call: ''dbg-function-at'' with: ip. src := Lisp call: ''dbg-source-at'' with: ip. fr := Lisp call: ''array-new'' with: 5. self oopAtPut: fr i: 0 v: (self stInt: (self lmIndexAt: ip)). self oopAtPut: fr i: 1 v: (self stInt: ip). self oopAtPut: fr i: 2 v: (self lmCstr: src). self oopAtPut: fr i: 3 v: (self stInt: (Lisp call: ''dbg-line-at'' with: ip)). vars := Lisp call: ''array-new'' with: ((f and: [f ~= (Lisp call: ''dbg-function'' with: 0)]) ifTrue: [self lmFrameVars: f] ifFalse: [0]). np := f ifTrue: [Memory at: (Memory at: f + 24) + 8] ifFalse: [0]. k := 0. [k < (self oopSize: vars)] whileTrue: [v := Lisp call: ''array-new'' with: 2. self oopAtPut: v i: 0 v: (Lisp call: ''st-string'' with: (self lmVarName: f k: k)). self oopAtPut: v i: 1 v: (k < np ifTrue: [self lmWord: (Lisp call: ''dbg-param-value'' with: f with: cfp with: k)] ifFalse: [(cfp + (k - np)) < limit ifTrue: [self lmWord: (Lisp call: ''dbg-local-value'' with: cfp with: k - np)] ifFalse: [(Lisp at: ''st-nil'')]]). self oopAtPut: vars i: k v: v. k := k + 1]. self oopAtPut: fr i: 4 v: vars. self oopAtPut: r i: i v: fr. i := i + 1. cfp >= 3 ifTrue: [limit := Lisp call: ''dbg-caller-limit'' with: cfp. ip := Lisp call: ''dbg-caller-ip'' with: cfp. cfp := Lisp call: ''dbg-caller-fp'' with: cfp]].
    ^r
  ]
  SysRtMisc class >> lmScan: start end: end op: op target: target [
    <lisp: ''lm-scan''>
    | p n i seen out k |
    "(par tranches de 65536 : le tampon de dbg-read-code!, 24 octets par instruction, jamais rendu)"
    p := start.
    seen := SysRtBase hashNew: 0.
    out := SysRtBase vecNew.
    k := 0.
    [p < end] whileTrue: [
      n := Lisp call: ''dbg-read-code!'' with: p with: ((end - p) < 65536 ifTrue: [end - p] ifFalse: [65536]).
      i := 0.
      [i < n] whileTrue: [((Lisp call: ''dbg-code-op'' with: i) = op and: [(Lisp call: ''dbg-code-a'' with: i) = target]) ifTrue: [k := self lmIndexAt: p + i. (k >= 0 and: [(SysRtBase hashHas: seen k: k + 1) not]) ifTrue: [SysRtBase hashPut: seen k: k + 1 v: 1. SysRtBase vecPush: out x: k]]. i := i + 1].
      p := n > 0 ifTrue: [p + n] ifFalse: [end]].
    ^out
  ]
  SysRtMisc class >> lmCallees: f [
    <lisp: ''lm-callees''>
    | n i seen out k |
    n := Lisp call: ''dbg-read-code!'' with: (Memory at: f + 8) with: (Memory at: f + 16) - (Memory at: f + 8).
    i := 0.
    seen := SysRtBase hashNew: 0.
    out := SysRtBase vecNew.
    k := 0.
    [i < n] whileTrue: [(Lisp call: ''dbg-code-op'' with: i) = (Lisp at: ''lm-opcode-call'') ifTrue: [k := self lmIndexAt: (Lisp call: ''dbg-code-a'' with: i). (k >= 0 and: [(SysRtBase hashHas: seen k: k + 1) not]) ifTrue: [SysRtBase hashPut: seen k: k + 1 v: 1. SysRtBase vecPush: out x: k]]. i := i + 1].
    ^out
  ]
  SysRtMisc class >> lmInts: v [
    <lisp: ''lm-ints''>
    <returns: ''Oop''>
    | a i |
    Lisp call: ''gc-ensure!'' with: 64 + (8 * (Memory at: v + 8)).
    a := Lisp call: ''array-new'' with: (Memory at: v + 8).
    i := 0.
    [i < (Memory at: v + 8)] whileTrue: [self oopAtPut: a i: i v: (self stInt: (SysRtBase vecGet: v i: i)). i := i + 1].
    ^a
  ]
  SysRtMisc class >> lmObjectAt: p [
    <lisp: ''lm-object-at''>
    <var: #r type: ''Oop''>
    <returns: ''Oop''>
    | o r |
    o := (p >= (Lisp at: ''sth-base'') and: [p < (Lisp at: ''sth-end'')]) ifTrue: [Lisp call: ''heap-first''] ifFalse: [(p >= (Lisp at: ''eden-base'') and: [p < (Lisp at: ''om-free'')]) ifTrue: [Lisp call: ''eden-first''] ifFalse: [Lisp call: ''surv-first'']].
    r := (Lisp at: ''st-nil'').
    ((p bitAnd: 7) = 0 and: [Lisp call: ''heap-contains?'' with: p]) ifTrue: [[o and: [(r = (Lisp at: ''st-nil'')) and: [o <= p]]] whileTrue: [o = p ifTrue: [r := (o) as: ''Oop'']. o := Lisp call: ''heap-after'' with: o]].
    ^r
  ]
  SysRtMisc class >> isLmReadable: p n: n [
    <lisp: ''lm-readable?''>
    ^p >= 0 and: [(n <= (Memory heapEnd)) and: [p <= ((Memory heapEnd) - n)]]
  ]
  "valeur de la globale Lisp i (requête 6 de lm-query, sortie pour que x n''y soit pas gardé à
   travers le point sûr)"
  SysRtMisc class >> lmGlobalValue: i [
    <returns: ''Oop''>
    Lisp call: ''gc-ensure!'' with: 256.
    ^self lmWord: (Lisp call: ''dbg-global-value'' with: (SysRtBase vecGet: (Lisp at: ''dbg-globals'') i: i))
  ]
  "mot à l''adresse p (requête 18 de lm-query)"
  "requête 28 de lm-query : ancien mot de la globale name (SmallInteger, ou son écriture), v écrit ;
   nil pour une globale inconnue, pliée ou cachée (lue comme une constante par du code)"
  SysRtMisc class >> lmSwapGlobal: name v: v [
    <returns: ''Oop''>
    | i g old |
    i := 0.
    g := 0.
    [g = 0 and: [i < (Memory at: (Lisp at: ''dbg-globals'') + 8)]] whileTrue: [
      (SysRtBase strcmp: (Memory at: (SysRtBase vecGet: (Lisp at: ''dbg-globals'') i: i) + 0) b: name) = 0 ifTrue: [g := SysRtBase vecGet: (Lisp at: ''dbg-globals'') i: i].
      i := i + 1].
    (g = 0 or: [((Memory at: g + 16) bitAnd: 3) ~= 0]) ifTrue: [^Lisp at: ''st-nil''].
    old := Memory at: (Memory at: g + 8).
    Memory at: (Memory at: g + 8) put: v.
    Lisp call: ''gc-ensure!'' with: 256.
    ^self lmWord: old
  ]
  SysRtMisc class >> lmPeek: p [
    <returns: ''Oop''>
    (self isLmReadable: p n: 8) ifFalse: [^Lisp at: ''st-nil''].
    Lisp call: ''gc-ensure!'' with: 256.
    ^self lmWord: (Memory at: p)
  ]
  SysRtMisc class >> lmQuery: k x: x [
    <lisp: ''lm-query''>
    <returns: ''Oop''>
    <arg: #x type: ''Oop''>
    | nf f i n a f2 p s verbose ok old |
    nf := Memory at: (Lisp at: ''dbg-fns'') + 8.
    k = 0 ifTrue: [^self stInt: nf].
    k = 1 ifTrue: [((self isInt: x) and: [((self intVal: x) >= 0) and: [(self intVal: x) < nf]]) ifTrue: [^self lmFunctionInfo: (self intVal: x)]. ^(0) as: ''Oop''].
    k = 2 ifTrue: [((self isInt: x) and: [((self intVal: x) >= 0) and: [(self intVal: x) < nf]]) ifTrue: [f := Lisp call: ''dbg-function'' with: (self intVal: x). (Memory at: f + 48) > 0 ifTrue: [^self lmSbString: (Lisp call: ''dbg-source-into!'' with: (self lmReset) with: f)]. ^(Lisp at: ''st-nil'')]. ^(0) as: ''Oop''].
    k = 3 ifTrue: [((self isInt: x) and: [((self intVal: x) >= 0) and: [(self intVal: x) < nf]]) ifTrue: [^self lmSbString: (Lisp call: ''dbg-disasm-into!'' with: (self lmReset) with: (Lisp call: ''dbg-function'' with: (self intVal: x)))]. ^(0) as: ''Oop''].
    k = 4 ifTrue: [^self stInt: (Memory at: (Lisp at: ''dbg-globals'') + 8)].
    k = 5 ifTrue: [((self isInt: x) and: [((self intVal: x) >= 0) and: [(self intVal: x) < (Memory at: (Lisp at: ''dbg-globals'') + 8)]]) ifTrue: [^self lmGlobalInfo: (self intVal: x)]. ^(0) as: ''Oop''].
    k = 6 ifTrue: [((self isInt: x) and: [((self intVal: x) >= 0) and: [(self intVal: x) < (Memory at: (Lisp at: ''dbg-globals'') + 8)]]) ifTrue: [^self lmGlobalValue: (self intVal: x)]. ^(0) as: ''Oop''].
    k = 7 ifTrue: [^self stInt: (Memory at: (Lisp at: ''dbg-structs'') + 8)].
    k = 8 ifTrue: [((self isInt: x) and: [((self intVal: x) >= 0) and: [(self intVal: x) < (Memory at: (Lisp at: ''dbg-structs'') + 8)]]) ifTrue: [^self lmStructInfo: (self intVal: x)]. ^(0) as: ''Oop''].
    k = 9 ifTrue: [^self lmBacktrace].
    k = 10 ifTrue: [(self isInt: x) ifTrue: [^(self lmObjectAt: (self intVal: x)) as: ''Oop'']. ^(0) as: ''Oop''].
    k = 11 ifTrue: [i := 0. n := 64. a := 0. [i < (Memory at: (Lisp at: ''dbg-files'') + 8)] whileTrue: [n := (n + 8) + (self lmStrBytes: (SysRtBase strlen: (self lmFileName: i))). i := i + 1]. Lisp call: ''gc-ensure!'' with: n. a := Lisp call: ''array-new'' with: (Memory at: (Lisp at: ''dbg-files'') + 8). i := 0. [i < (Memory at: (Lisp at: ''dbg-files'') + 8)] whileTrue: [self oopAtPut: a i: i v: (Lisp call: ''st-string'' with: (self lmFileName: i)). i := i + 1]. ^a].
    k = 12 ifTrue: [(self isInt: x) ifTrue: [^self stInt: (self lmIndexAt: (self intVal: x))]. ^(0) as: ''Oop''].
    k = 13 ifTrue: [(Lisp call: ''bytes-obj?'' with: x) ifTrue: [^self stInt: (self lmIndexNamed: (Lisp call: ''oop-cstr'' with: x))]. ^(0) as: ''Oop''].
    (k >= 14 and: [k <= 16]) ifTrue: [((self isInt: x) and: [((self intVal: x) >= 0) and: [(self intVal: x) < nf]]) ifTrue: [f2 := Lisp call: ''dbg-function'' with: (self intVal: x). ^self lmInts: (k = 14 ifTrue: [self lmScan: 0 end: (Lisp call: ''dbg-code-size'') op: (Lisp at: ''lm-opcode-call'') target: (Memory at: f2 + 8)] ifFalse: [k = 15 ifTrue: [self lmCallees: f2] ifFalse: [self lmScan: 0 end: (Lisp call: ''dbg-code-size'') op: (Lisp at: ''lm-opcode-push'') target: (Memory at: f2 + 8)]])]. ^(0) as: ''Oop''].
    k = 17 ifTrue: [((self isPtr: x) and: [((self oopClass: x) = (Lisp at: ''cls-array'')) and: [((self oopSize: x) = 2) and: [(self isInt: (self oopAt: x i: 0)) and: [Lisp call: ''bytes-obj?'' with: (self oopAt: x i: 1)]]]]) ifTrue: [p := self intVal: (self oopAt: x i: 0). s := Lisp call: ''dbg-struct-named'' with: (Lisp call: ''oop-cstr'' with: (self oopAt: x i: 1)). (s and: [self isLmReadable: p n: (Memory at: s + 8)]) ifTrue: [^self lmSbString: (Lisp call: ''dbg-describe-into!'' with: (self lmReset) with: p with: (Memory at: s + 0))]. ^(Lisp at: ''st-nil'')]. ^(0) as: ''Oop''].
    k = 18 ifTrue: [(self isInt: x) ifTrue: [^self lmPeek: (self intVal: x)]. ^(0) as: ''Oop''].
    k = 24 ifTrue: [^self lmSbString: (Lisp call: ''image-contract-into!'' with: (self lmReset))].
    k = 25 ifTrue: [(Lisp call: ''bytes-obj?'' with: x) ifTrue: [^(self lmFolding: (SysRtBase strdup: (Lisp call: ''oop-cstr'' with: x))) as: ''Oop'']. ^(0) as: ''Oop''].
    k = 26 ifTrue: [(self isLmStrings2: x) ifTrue: [^Lisp call: ''lm-sys-env'' with: x]. ^(0) as: ''Oop''].
    k = 27 ifTrue: [(self isLmSysUnit: x) ifTrue: [^Lisp call: ''lm-sys-install'' with: x]. ^(0) as: ''Oop''].
    "échange du mot d''une globale nommée, {nom. SmallInteger} : l''ancien mot (LispEnvironment
     swapGlobal:with:, étape 10g) ; une globale inconnue, pliée ou cachée n''est pas écrite"
    k = 28 ifTrue: [
      ((self isPtr: x) and: [((self oopClass: x) = (Lisp at: ''cls-array'')) and: [((self oopSize: x) = 2) and: [(Lisp call: ''bytes-obj?'' with: (self oopAt: x i: 0)) and: [self isInt: (self oopAt: x i: 1)]]]]) ifTrue: [
        ^self lmSwapGlobal: (Lisp call: ''oop-cstr'' with: (self oopAt: x i: 0)) v: (self intVal: (self oopAt: x i: 1))].
      ^(0) as: ''Oop''].
    "appel d''une fonction nommée, {nom. arguments (0 à 4 SmallInteger)} : son mot rendu
     (LispEnvironment call:with:, étape 10g, au lieu d''évaluer (f a b)) ; nil si elle est inconnue
     ou d''une autre arité"
    k = 29 ifTrue: [
      ((self isPtr: x) and: [((self oopClass: x) = (Lisp at: ''cls-array'')) and: [((self oopSize: x) = 2) and: [(Lisp call: ''bytes-obj?'' with: (self oopAt: x i: 0)) and: [(self isPtr: (self oopAt: x i: 1)) and: [((self oopClass: (self oopAt: x i: 1)) = (Lisp at: ''cls-array'')) and: [(self oopSize: (self oopAt: x i: 1)) <= 4]]]]]]) ifTrue: [
        ^self lmCall: (Lisp call: ''oop-cstr'' with: (self oopAt: x i: 0)) args: (self oopAt: x i: 1)].
      ^(0) as: ''Oop''].
    "instruction du code de la VM, {adresse. mot} : le mot (0 opcode, 1 et 2 opérandes) ; nil hors du
     code (LispEnvironment instructionAt:, étape 10g : sondes)"
    k = 30 ifTrue: [
      ((self isPtr: x) and: [((self oopClass: x) = (Lisp at: ''cls-array'')) and: [((self oopSize: x) = 2) and: [(self isInt: (self oopAt: x i: 0)) and: [(self isInt: (self oopAt: x i: 1)) and: [((self intVal: (self oopAt: x i: 0)) >= 0) and: [((self intVal: (self oopAt: x i: 1)) >= 0) and: [(self intVal: (self oopAt: x i: 1)) <= 2]]]]]]]) ifTrue: [
        ^self lmCodeWord: (self intVal: (self oopAt: x i: 0)) i: (self intVal: (self oopAt: x i: 1))].
      ^(0) as: ''Oop''].
    "instruction écrite dans le code de la VM, {adresse. opcode. a. b} (CODE_PATCH : le code natif est
     jeté) : true, ou nil si la VM la refuse (LispEnvironment instructionAt:put:, étape 10g : sondes)"
    k = 31 ifTrue: [
      ((self isPtr: x) and: [((self oopClass: x) = (Lisp at: ''cls-array'')) and: [((self oopSize: x) = 4) and: [(self isInt: (self oopAt: x i: 0)) and: [(self isInt: (self oopAt: x i: 1)) and: [(self isInt: (self oopAt: x i: 2)) and: [(self isInt: (self oopAt: x i: 3)) and: [(self intVal: (self oopAt: x i: 0)) >= 0]]]]]]]) ifTrue: [
        ^self lmCodePatch: (self intVal: (self oopAt: x i: 0)) op: (self intVal: (self oopAt: x i: 1)) a: (self intVal: (self oopAt: x i: 2)) b: (self intVal: (self oopAt: x i: 3))].
      ^(0) as: ''Oop''].
    ^(0) as: ''Oop''
  ]
  "requête 30 de lm-query : le mot i de l''instruction à l''adresse a (CODE_READ), nil hors du code"
  SysRtMisc class >> lmCodeWord: a i: i [
    <returns: ''Oop''>
    | old b r w |
    old := SysRtBase regionEnter.
    b := SysRtBase rsbNew.
    SysRtBase sbInt: b n: a.
    SysRtBase sbPutc: b c: 32.
    SysRtBase sbInt: b n: 1.
    r := Sys op: 62 p1: (SysRtBase sbStr: b) l1: (SysRtBase sbLen: b) p2: 0 l2: 0.
    w := 0.
    r = 1 ifTrue: [
      b := SysRtBase ralloc: 24.
      Sys op: 21 p1: b l1: 24 p2: 0 l2: 0.
      w := Memory at: b + (8 * i)].
    SysRtBase regionLeave: old.
    r = 1 ifFalse: [^Lisp at: ''st-nil''].
    Lisp call: ''gc-ensure!'' with: 256.
    ^self lmWord: w
  ]
  "requête 31 de lm-query : l''instruction {op a b} écrite à l''adresse p (CODE_PATCH) ; true, ou nil"
  SysRtMisc class >> lmCodePatch: p op: op a: a b: b [
    <returns: ''Oop''>
    | old pa pb r |
    old := SysRtBase regionEnter.
    pa := SysRtBase rsbNew.
    SysRtBase sbInt: pa n: p.
    pb := SysRtBase ralloc: 24.
    Memory at: pb put: op.
    Memory at: pb + 8 put: a.
    Memory at: pb + 16 put: b.
    r := Sys op: 65 p1: (SysRtBase sbStr: pa) l1: (SysRtBase sbLen: pa) p2: pb l2: 24.
    SysRtBase regionLeave: old.
    r = 0 ifFalse: [^Lisp at: ''st-nil''].
    ^Lisp at: ''st-true''
  ]
  "requête 29 de lm-query : la fonction name appelée avec les entiers de args (lus avant l''appel)
   ; nil si inconnue, d''une autre arité ou si un argument n''est pas un SmallInteger"
  SysRtMisc class >> lmCall: name args: args [
    <returns: ''Oop''>
    <arg: #args type: ''Oop''>
    | i f n e a0 a1 a2 a3 r |
    i := self lmIndexNamed: name.
    i < 0 ifTrue: [^Lisp at: ''st-nil''].
    f := SysRtBase vecGet: (Lisp at: ''dbg-fns'') i: i.
    n := self oopSize: args.
    (Memory at: (Memory at: f + 24) + 8) = n ifFalse: [^Lisp at: ''st-nil''].
    i := 0.
    [i < n] whileTrue: [(self isInt: (self oopAt: args i: i)) ifFalse: [^Lisp at: ''st-nil'']. i := i + 1].
    e := Memory at: f + 8.
    a0 := n > 0 ifTrue: [self intVal: (self oopAt: args i: 0)] ifFalse: [0].
    a1 := n > 1 ifTrue: [self intVal: (self oopAt: args i: 1)] ifFalse: [0].
    a2 := n > 2 ifTrue: [self intVal: (self oopAt: args i: 2)] ifFalse: [0].
    a3 := n > 3 ifTrue: [self intVal: (self oopAt: args i: 3)] ifFalse: [0].
    r := 0.
    n = 0 ifTrue: [r := e value].
    n = 1 ifTrue: [r := e value: a0].
    n = 2 ifTrue: [r := e value: a0 value: a1].
    n = 3 ifTrue: [r := e value: a0 value: a1 value: a2].
    n = 4 ifTrue: [r := e value: a0 value: a1 value: a2 value: a3].
    Lisp call: ''gc-ensure!'' with: 256.
    ^self lmWord: r
  ]
  SysRtMisc class >> isLmStrings: a [
    <lisp: ''lm-strings?''>
    <arg: #a type: ''Oop''>
    | i ok |
    i := 0.
    ok := (self isPtr: a) and: [(self oopClass: a) = (Lisp at: ''cls-array'')].
    [ok and: [i < (self oopSize: a)]] whileTrue: [(Lisp call: ''bytes-obj?'' with: (self oopAt: a i: i)) not ifTrue: [ok := 0]. i := i + 1].
    ^ok
  ]
  SysRtMisc class >> isLmInts: a [
    <lisp: ''lm-ints?''>
    <arg: #a type: ''Oop''>
    | i ok |
    i := 0.
    ok := (self isPtr: a) and: [(self oopClass: a) = (Lisp at: ''cls-array'')].
    [ok and: [i < (self oopSize: a)]] whileTrue: [(self isInt: (self oopAt: a i: i)) not ifTrue: [ok := 0]. i := i + 1].
    ^ok
  ]
  SysRtMisc class >> isLmStrings2: x [
    <lisp: ''lm-strings2?''>
    <arg: #x type: ''Oop''>
    ^(self isPtr: x) and: [((self oopClass: x) = (Lisp at: ''cls-array'')) and: [((self oopSize: x) = 2) and: [(self isLmStrings: (self oopAt: x i: 0)) and: [self isLmStrings: (self oopAt: x i: 1)]]]]
  ]
  SysRtMisc class >> lmGlobalIndex: s [
    <lisp: ''lm-global-index''>
    | i r |
    i := (Memory at: (Lisp at: ''dbg-globals'') + 8) - 1.
    r := -1.
    [r < 0 and: [i >= 0]] whileTrue: [(SysRtBase strcmp: (Memory at: (SysRtBase vecGet: (Lisp at: ''dbg-globals'') i: i) + 0) b: s) = 0 ifTrue: [r := i]. i := i - 1].
    ^r
  ]
  SysRtMisc class >> isLmSysUnit: x [
    <lisp: ''lm-sys-unit?''>
    <arg: #x type: ''Oop''>
    ^(self isPtr: x) and: [((self oopClass: x) = (Lisp at: ''cls-array'')) and: [((self oopSize: x) = 9) and: [(Lisp call: ''bytes-obj?'' with: (self oopAt: x i: 0)) and: [(((self oopSize: (self oopAt: x i: 0)) rem: 24) = 0) and: [(Lisp call: ''bytes-obj?'' with: (self oopAt: x i: 1)) and: [(self isLmInts: (self oopAt: x i: 2)) and: [(((self oopSize: (self oopAt: x i: 2)) rem: 2) = 0) and: [(self isPtr: (self oopAt: x i: 3)) and: [((self oopClass: (self oopAt: x i: 3)) = (Lisp at: ''cls-array'')) and: [(((self oopSize: (self oopAt: x i: 3)) rem: 2) = 0) and: [(self isLmInts: (self oopAt: x i: 4)) and: [(self isInt: (self oopAt: x i: 5)) and: [(self isInt: (self oopAt: x i: 6)) and: [(self isInt: (self oopAt: x i: 7)) and: [self isInt: (self oopAt: x i: 8)]]]]]]]]]]]]]]]
  ]
  SysRtMisc class >> lmSysError: s [
    <lisp: ''lm-sys-error''>
    <returns: ''Oop''>
    Lisp call: ''gc-ensure!'' with: 64 + (self lmStrBytes: (SysRtBase strlen: s)).
    ^Lisp call: ''st-string'' with: s
  ]
  SysRtMisc class >> isLmFolds: f g: g [
    <lisp: ''lm-folds?''>
    | v i r |
    v := Memory at: f + 72.
    i := 0.
    r := 0.
    [r not and: [i < (Memory at: v + 8)]] whileTrue: [(SysRtBase strcmp: (self lmGlobalName: (SysRtBase vecGet: v i: i)) b: g) = 0 ifTrue: [r := 1]. i := i + 1].
    ^r
  ]
  SysRtMisc class >> lmFolding: g [
    <lisp: ''lm-folding''>
    <returns: ''Oop''>
    | v i nf f |
    v := SysRtBase vecNew.
    i := 0.
    nf := Memory at: (Lisp at: ''dbg-fns'') + 8.
    [i < nf] whileTrue: [f := Lisp call: ''dbg-function'' with: i. ((self isLmFolds: f g: g) and: [(self lmIndexNamed: (Memory at: f + 0)) = i]) ifTrue: [SysRtBase vecPush: v x: i]. i := i + 1].
    SysRtBase free: g.
    Lisp call: ''gc-ensure!'' with: (self lmNamesBytes: v global: 0).
    ^self lmNames: v global: 0
  ]
  SysRtMisc class >> primSplitNul: argc [
    <lisp: ''prim-split-nul''>
    | rcv len k bytes at p a j s |
    rcv := self arg: argc i: 0.
    len := 0.
    k := 0.
    bytes := 0.
    at := 0.
    p := 0.
    (Lisp call: ''bytes-obj?'' with: rcv) not ifTrue: [^0].
    len := self oopSize: rcv.
    p := Memory in: (rcv + 24) + at count: len - at find: (Lisp at: ''split-nul-byte'') count: 1.
    [p >= 0] whileTrue: [k := k + 1. bytes := (bytes + 32) + ((p + 7) bitAnd: -8). at := (at + p) + 1. p := Memory in: (rcv + 24) + at count: len - at find: (Lisp at: ''split-nul-byte'') count: 1].
    Lisp call: ''gc-ensure!'' with: (64 + (8 * k)) + bytes.
    (Lisp call: ''gc-free-bytes'') < ((64 + (8 * k)) + bytes) ifTrue: [^0].
    rcv := self arg: argc i: 0.
    a := Lisp call: ''array-new'' with: k.
    j := 0.
    s := 0.
    at := 0.
    [j < k] whileTrue: [p := Memory in: (rcv + 24) + at count: len - at find: (Lisp at: ''split-nul-byte'') count: 1. s := Lisp call: ''oop-alloc'' with: (Lisp at: ''cls-string'') with: self fmtBytes with: p. Memory copyTo: s + 24 from: (rcv + 24) + at count: p. self oopAtPut: a i: j v: s. at := (at + p) + 1. j := j + 1].
    self primReturn: argc v: a.
    ^1
  ]
  SysRtMisc class >> statNumber: p n: n [
    <lisp: ''stat-number''>
    | v i c |
    v := 0.
    i := 0.
    c := 0.
    [i < n] whileTrue: [c := Memory u8At: p + i. (c >= 48 and: [(c <= 57) and: [v < 100000000000000000]]) ifTrue: [v := (v * 10) + (c - 48)]. i := i + 1].
    ^v
  ]
  SysRtMisc class >> primStatFields: argc [
    <lisp: ''prim-stat-fields''>
    | rcv off named len at k nf p bytes a b |
    rcv := self arg: argc i: 0.
    off := self arg: argc i: 1.
    named := (self arg: argc i: 2) = (Lisp at: ''st-true'').
    len := 0.
    at := 0.
    k := 0.
    nf := 0.
    p := 0.
    bytes := 0.
    ((Lisp call: ''bytes-obj?'' with: rcv) not or: [(self isInt: off) not]) ifTrue: [^0].
    len := self oopSize: rcv.
    at := (self intVal: off) - 1.
    (at < 0 or: [at > len]) ifTrue: [^0].
    nf := named ifTrue: [9] ifFalse: [8].
    [k < nf] whileTrue: [p := Memory in: (rcv + 24) + at count: len - at find: (Lisp at: ''split-nul-byte'') count: 1. p < 0 ifTrue: [^0]. Memory at: (Lisp at: ''stat-at'') + (k * 8) put: at. Memory at: (Lisp at: ''stat-len'') + (k * 8) put: p. at := (at + p) + 1. k := k + 1].
    bytes := ((256 + (Memory at: (Lisp at: ''stat-len'') + (0 * 8))) + (Memory at: (Lisp at: ''stat-len'') + ((nf - 2) * 8))) + (Memory at: (Lisp at: ''stat-len'') + ((nf - 1) * 8)).
    Lisp call: ''gc-ensure!'' with: bytes.
    (Lisp call: ''gc-free-bytes'') < bytes ifTrue: [^0].
    rcv := self arg: argc i: 0.
    a := Lisp call: ''array-new'' with: 10.
    b := named ifTrue: [1] ifFalse: [0].
    named ifTrue: [self oopAtPut: a i: 0 v: (self primStatString: rcv k: 0)].
    k := 0.
    [k < 6] whileTrue: [self oopAtPut: a i: k + 1 v: (self stInt: (self statNumber: ((rcv as: ''Word'') + 24) + (Memory at: (Lisp at: ''stat-at'') + ((b + k) * 8)) n: (Memory at: (Lisp at: ''stat-len'') + ((b + k) * 8)))). k := k + 1].
    self oopAtPut: a i: 7 v: (self primStatString: rcv k: b + 6).
    (Memory at: (Lisp at: ''stat-len'') + ((b + 7) * 8)) > 0 ifTrue: [self oopAtPut: a i: 8 v: (self primStatString: rcv k: b + 7)].
    self oopAtPut: a i: 9 v: (self stInt: at + 1).
    self primReturn: argc v: a.
    ^1
  ]
  SysRtMisc class >> primStatString: rcv k: k [
    <lisp: ''prim-stat-string''>
    <returns: ''Oop''>
    <arg: #rcv type: ''Oop''>
    | s |
    s := Lisp call: ''oop-alloc'' with: (Lisp at: ''cls-string'') with: self fmtBytes with: (Memory at: (Lisp at: ''stat-len'') + (k * 8)).
    Memory copyTo: s + 24 from: (rcv + 24) + (Memory at: (Lisp at: ''stat-at'') + (k * 8)) count: (Memory at: (Lisp at: ''stat-len'') + (k * 8)).
    ^s
  ]
  SysRtMisc class >> runPrim8: n argc: argc [
    <lisp: ''run-prim8!''>
    <var: #r type: ''Oop''>
    | k r |
    n caseOf: {[250] -> [^self primSplitNul: argc]. [251] -> [^self primStatFields: argc]. [245] -> [k := self arg: argc i: 1. (argc = 2 and: [(self isInt: k) and: [Lisp call: ''dbg-load!'']]) ifTrue: [r := self lmQuery: (self intVal: k) x: (self arg: argc i: 2). r ifTrue: [^self primReturn: argc v: r]. ^0]. ^0]} otherwise: [^(Lisp at: ''prim-unknown'')]
  ]
  SysRtMisc class >> methPrim: m [
    <inline>
    <arg: #m type: ''Oop''>
    ^self intVal: (self oopAt: m i: 7)
  ]
  SysRtMisc class >> isFrozen: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(self isPtr: o) and: [(Memory at: o + 16) bitAnd: 8]
  ]
  SysRtMisc class >> methCode: m [
    <inline>
    <arg: #m type: ''Oop''>
    <returns: ''Oop''>
    ^self oopAt: m i: 4
  ]
  SysRtMisc class >> methOwner: m [
    <inline>
    <arg: #m type: ''Oop''>
    <returns: ''Oop''>
    ^self oopAt: m i: 6
  ]
  SysRtMisc class >> argSlot: argc i: i [
    <inline>
    ^(Lisp at: ''ip-sp'') - ((argc - i) + 1)
  ]
  SysRtMisc class >> push: v [
    <arg: #v type: ''Oop''>
    self ctxAtPut: (Lisp at: ''ip-ctx'') i: (Lisp at: ''ip-sp'') v: v.
    Lisp at: ''ip-sp'' put: (Lisp at: ''ip-sp'') + 1
  ]
  SysRtMisc class >> barrier: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^((Memory at: o + 16) bitAnd: 72) ifTrue: [Lisp call: ''barrier-hit!'' with: o] ifFalse: [0]
  ]
  SysRtMisc class >> oopSize: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(Memory at: o + 16) >> 8
  ]
  SysRtMisc class >> methNargs: m [
    <inline>
    <arg: #m type: ''Oop''>
    ^self intVal: (self oopAt: m i: 0)
  ]
  SysRtMisc class >> methNtemps: m [
    <inline>
    <arg: #m type: ''Oop''>
    ^self intVal: (self oopAt: m i: 1)
  ]
  SysRtMisc class >> isYoung: v [
    <inline>
    <arg: #v type: ''Oop''>
    ^(v >= (Lisp at: ''nur-lo'')) and: [(v < (Lisp at: ''nur-hi'')) and: [self isPtr: v]]
  ]
  SysRtMisc class >> oopClass: o [
    <inline>
    <arg: #o type: ''Oop''>
    <returns: ''Oop''>
    ^(o bitAnd: 3) = 0 ifTrue: [(Memory at: o) as: ''Oop''] ifFalse: [(o bitAnd: 1) = 1 ifTrue: [Lisp at: ''cls-smallint''] ifFalse: [Lisp at: ''cls-smallfloat'']]
  ]
  SysRtMisc class >> oopByteAtPut: o i: i v: v [
    <inline>
    <arg: #o type: ''Oop''>
    ^Memory u8At: (o + 24) + i put: v
  ]
  SysRtMisc class >> methStack: m [
    <inline>
    <arg: #m type: ''Oop''>
    ^self intVal: (self oopAt: m i: 2)
  ]
  SysRtMisc class >> isFitsInt: r [
    <inline>
    ^((r << 1) >> 1) = r
  ]
  SysRtMisc class >> isImm: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^o bitAnd: 3
  ]
  SysRtMisc class >> oopFmt: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(Memory at: o + 16) bitAnd: 3
  ]
  SysRtMisc class >> oopAt: o i: i [
    <inline>
    <arg: #o type: ''Oop''>
    <returns: ''Oop''>
    ^(Memory at: o + ((i + 3) * 8)) as: ''Oop''
  ]
  SysRtMisc class >> methLits: m [
    <inline>
    <arg: #m type: ''Oop''>
    <returns: ''Oop''>
    ^self oopAt: m i: 3
  ]
  SysRtMisc class >> oopAtPut: o i: i v: v [
    <inline>
    <barrier>
    <arg: #o type: ''Oop''>
    <arg: #v type: ''Oop''>
    | p |
    p := o + (24 + (8 * i)).
    Memory at: p put: v.
    ^Lisp call: ''wb-at!'' with: o with: p with: v
  ]
  SysRtMisc class >> fwd: v [
    <inline>
    <arg: #v type: ''Oop''>
    <returns: ''Oop''>
    ^(Lisp at: ''fwd-live'') ifTrue: [(Lisp call: ''fwd-chase'' with: v) as: ''Oop''] ifFalse: [v]
  ]
  SysRtMisc class >> stBool: b [
    <inline>
    <returns: ''Oop''>
    ^b ifTrue: [Lisp at: ''st-true''] ifFalse: [Lisp at: ''st-false'']
  ]
  SysRtMisc class >> isPtr: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(o bitAnd: 3) not
  ]
  SysRtMisc class >> isInt: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^o bitAnd: 1
  ]
  SysRtMisc class >> oopByteAt: o i: i [
    <inline>
    <arg: #o type: ''Oop''>
    ^Memory u8At: (o + 24) + i
  ]
  SysRtMisc class >> ctxAtPut: o i: i v: v [
    <inline>
    <barrier>
    <arg: #o type: ''Oop''>
    <arg: #v type: ''Oop''>
    ^Memory at: o + ((i + 3) * 8) put: v
  ]
  SysRtMisc class >> methSel: m [
    <inline>
    <arg: #m type: ''Oop''>
    <returns: ''Oop''>
    ^self oopAt: m i: 5
  ]
  SysRtMisc class >> max: a b: b [
    <inline>
    ^a > b ifTrue: [a] ifFalse: [b]
  ]
  SysRtMisc class >> isFwdReplaced: v [
    <inline>
    <arg: #v type: ''Oop''>
    ^(self isPtr: v) and: [(Memory at: v + 16) bitAnd: 32]
  ]
  SysRtMisc class >> intVal: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^o >> 1
  ]
  SysRtMisc class >> arg: argc i: i [
    <inline>
    <returns: ''Oop''>
    ^self oopAt: (Lisp at: ''ip-ctx'') i: (self argSlot: argc i: i)
  ]
  SysRtMisc class >> min: a b: b [
    <inline>
    ^a < b ifTrue: [a] ifFalse: [b]
  ]
  SysRtMisc class >> isFloat: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(o bitAnd: 7) = 2
  ]
  SysRtMisc class >> stInt: n [
    <inline>
    <returns: ''Oop''>
    ^((n << 1) bitOr: 1) as: ''Oop''
  ]
  SysRtMisc class >> primReturn: argc v: v [
    <inline>
    <arg: #v type: ''Oop''>
    Lisp at: ''ip-sp'' put: (Lisp at: ''ip-sp'') - (argc + 1).
    self push: v.
    ^1
  ]
  SysRtMisc class >> mLits [ <constant> ^3 ]
  SysRtMisc class >> probeCap [ <constant> ^4096 ]
  SysRtMisc class >> cFixed [ <constant> ^6 ]
  SysRtMisc class >> mCode [ <constant> ^4 ]
  SysRtMisc class >> cPc [ <constant> ^1 ]
  SysRtMisc class >> fmtPtr [ <constant> ^0 ]
  SysRtMisc class >> cSender [ <constant> ^0 ]
  SysRtMisc class >> cMethod [ <constant> ^3 ]
  SysRtMisc class >> cOuter [ <constant> ^5 ]
  SysRtMisc class >> cRcv [ <constant> ^4 ]
  SysRtMisc class >> fmtBytes [ <constant> ^1 ]
  SysRtMisc class >> metaEscaped [ <constant> ^128 ]
  SysRtMisc class >> probeWidth [ <constant> ^5 ]
  SysRtMisc class >> cSp [ <constant> ^2 ]
  SysRtMisc class >> mJit [ <constant> ^11 ]
]' ]
  "src/lang/stdlib.lisp : prélude du langage Lisp (vecteurs, tampons de chaînes, tables de hachage, allocation) ; étape 10e (#310)"
  SysRuntime class >> baseSource [ ^'SysModule subclass: SysRtBase [
  SysRtBase class >> mfreeClass: n [
    <lisp: ''mfree-class''>
    | c s |
    n <= 256 ifTrue: [^(n >> 3) - 1].
    c := 32.
    s := 512.
    [s < n and: [c < 47]] whileTrue: [s := s << 1. c := c + 1].
    ^c
  ]
  SysRtBase class >> mfreeInit [
    <lisp: ''mfree-init!''>
    Lisp at: ''mfree-heads'' put: (Lisp at: ''heap-ptr'').
    Lisp at: ''heap-ptr'' put: (Lisp at: ''heap-ptr'') + 384.
    ^Memory fill: (Lisp at: ''mfree-heads'') words: 48 with: 0
  ]
  SysRtBase class >> mbump: n [
    <lisp: ''mbump''>
    | p |
    p := (Lisp at: ''heap-ptr'').
    (p + (n + 8)) > (Memory heapEnd) ifTrue: [^0].
    Memory at: p put: n.
    Lisp at: ''heap-ptr'' put: p + (n + 8).
    ^p + 8
  ]
  SysRtBase class >> mfreeTakeLarge: n c: c [
    <lisp: ''mfree-take-large!''>
    | b prev p size |
    b := c.
    prev := 0.
    p := 0.
    size := 0.
    [b <= 47] whileTrue: [prev := 0. p := Memory at: (Lisp at: ''mfree-heads'') + (b * 8). [p ~= 0] whileTrue: [size := Memory at: p - 8. size >= n ifTrue: [prev = 0 ifTrue: [Memory at: (Lisp at: ''mfree-heads'') + (b * 8) put: (Memory at: p)] ifFalse: [Memory at: prev put: (Memory at: p)]. Lisp at: ''mfree-bytes'' put: (Lisp at: ''mfree-bytes'') - (size + 8). (size - n) >= 64 ifTrue: [Memory at: p - 8 put: n. Memory at: p + n put: (size - n) - 8. self free: p + (n + 8). size := n]. Memory fill: p words: size >> 3 with: 0. ^p]. prev := p. p := Memory at: p]. b := b + 1]
  ]
  SysRtBase class >> malloc: n [
    <lisp: ''malloc''>
    | n2 c p |
    n2 := n < 8 ifTrue: [8] ifFalse: [(n + 7) bitAnd: -8].
    c := 0.
    p := 0.
    (Lisp at: ''mfree-heads'') = 0 ifTrue: [self mfreeInit].
    c := self mfreeClass: n2.
    c < 32 ifTrue: [p := Memory at: (Lisp at: ''mfree-heads'') + (c * 8). p ~= 0 ifTrue: [Memory at: (Lisp at: ''mfree-heads'') + (c * 8) put: (Memory at: p). Lisp at: ''mfree-bytes'' put: (Lisp at: ''mfree-bytes'') - (n2 + 8). Memory fill: p words: n2 >> 3 with: 0. ^p]] ifFalse: [p := self mfreeTakeLarge: n2 c: c. p ~= 0 ifTrue: [^p]].
    ^self mbump: n2
  ]
  SysRtBase class >> free: p [
    <lisp: ''free''>
    | n c |
    (p ~= 0 and: [((Memory at: p - 8) bitAnd: 1) = 0]) ifTrue: [n := Memory at: p - 8. (Lisp at: ''mfree-heads'') = 0 ifTrue: [self mfreeInit]. c := self mfreeClass: n. Memory at: p put: (Memory at: (Lisp at: ''mfree-heads'') + (c * 8)). Memory at: (Lisp at: ''mfree-heads'') + (c * 8) put: p. Lisp at: ''mfree-bytes'' put: (Lisp at: ''mfree-bytes'') + (n + 8). ^0].
    ^0
  ]
  SysRtBase class >> mfreeTotal [
    <lisp: ''mfree-total''>
    ^(Lisp at: ''mfree-bytes'')
  ]
  SysRtBase class >> regionEnter [
    <lisp: ''region-enter!''>
    | old r |
    old := (Lisp at: ''cur-region'').
    r := self xmalloc: 24.
    Lisp at: ''cur-region'' put: r.
    ^old
  ]
  SysRtBase class >> regionLeave: old [
    <lisp: ''region-leave!''>
    | c next |
    c := Memory at: (Lisp at: ''cur-region'').
    next := 0.
    [c ~= 0] whileTrue: [next := Memory at: c. self free: c. c := next].
    self free: (Lisp at: ''cur-region'').
    Lisp at: ''cur-region'' put: old
  ]
  SysRtBase class >> ralloc: n [
    <lisp: ''ralloc''>
    | n2 r p c size |
    (Lisp at: ''cur-region'') = 0 ifTrue: [^self xmalloc: n].
    n2 := n < 8 ifTrue: [8] ifFalse: [(n + 7) bitAnd: -8].
    r := (Lisp at: ''cur-region'').
    p := 0.
    c := 0.
    size := 0.
    ((Memory at: r + 8) + (n2 + 8)) > (Memory at: r + 16) ifTrue: [size := self max: self regionChunk b: n2 + 16. c := self xmalloc: size. Memory at: c put: (Memory at: r). Memory at: r put: c. Memory at: r + 8 put: c + 8. Memory at: r + 16 put: c + size].
    p := Memory at: r + 8.
    Memory at: p put: (n2 bitOr: 1).
    Memory at: r + 8 put: p + (n2 + 8).
    ^p + 8
  ]
  SysRtBase class >> isRegionBlock: p [
    <lisp: ''region-block?''>
    ^(Memory at: p - 8) bitAnd: 1
  ]
  SysRtBase class >> rstrdup: s [
    <lisp: ''rstrdup''>
    | n |
    n := self strlen: s.
    ^self memcpy: (self ralloc: n + 1) src: s n: n + 1
  ]
  SysRtBase class >> xmalloc: n [
    <lisp: ''xmalloc''>
    | p |
    p := self malloc: n.
    p = 0 ifTrue: [Sys trap: 2].
    ^p
  ]
  SysRtBase class >> abs: x [
    <lisp: ''abs''>
    x < 0 ifTrue: [^x negated].
    ^x
  ]
  SysRtBase class >> atomicInc: p [
    <lisp: ''atomic-inc!''>
    ^Memory at: p atomicAdd: 1
  ]
  SysRtBase class >> atomicDec: p [
    <lisp: ''atomic-dec!''>
    ^Memory at: p atomicAdd: -1
  ]
  SysRtBase class >> memcpy: dst src: src n: n [
    <lisp: ''memcpy''>
    n > 0 ifTrue: [Memory copyTo: dst from: src count: n].
    ^dst
  ]
  SysRtBase class >> strlen: s [
    <lisp: ''strlen''>
    ^Memory stringLength: s
  ]
  SysRtBase class >> strcmp: a b: b [
    <lisp: ''strcmp''>
    | la lb |
    la := Memory stringLength: a.
    lb := Memory stringLength: b.
    ^Memory compare: a with: b count: (la < lb ifTrue: [la] ifFalse: [lb]) + 1
  ]
  SysRtBase class >> printStr: s [
    <lisp: ''print-str''>
    | i |
    i := 0.
    [Memory u8At: s + i] whileTrue: [Sys print: (Memory u8At: s + i). i := i + 1]
  ]
  SysRtBase class >> putStr: s [
    <lisp: ''put-str''>
    | i |
    i := 0.
    [Memory u8At: s + i] whileTrue: [Sys putChar: (Memory u8At: s + i). i := i + 1]
  ]
  SysRtBase class >> cons: a d: d [
    <lisp: ''cons''>
    | p |
    p := self xmalloc: 16.
    Memory at: p put: a.
    Memory at: p + 8 put: d.
    ^p
  ]
  SysRtBase class >> car: p [
    <lisp: ''car''>
    ^Memory at: p
  ]
  SysRtBase class >> cdr: p [
    <lisp: ''cdr''>
    ^Memory at: p + 8
  ]
  SysRtBase class >> listLength: l [
    <lisp: ''list-length''>
    | l2 n |
    l2 := l.
    n := 0.
    [l2] whileTrue: [n := n + 1. l2 := self cdr: l2].
    ^n
  ]
  SysRtBase class >> checkEq: actual expected: expected [
    <lisp: ''check-eq''>
    actual = expected ifTrue: [^0].
    Sys print: actual.
    Sys print: expected.
    Sys trap: 1
  ]
  SysRtBase class >> vecNew [
    <lisp: ''vec-new''>
    | v |
    v := self xmalloc: 24.
    Memory at: v + 16 put: 4.
    Memory at: v + 8 put: 0.
    Memory at: v + 0 put: (self xmalloc: 32).
    ^v
  ]
  SysRtBase class >> rvecNew [
    <lisp: ''rvec-new''>
    | v |
    v := self ralloc: 24.
    Memory at: v + 16 put: 4.
    Memory at: v + 0 put: (self ralloc: 32).
    ^v
  ]
  SysRtBase class >> vecGet: v i: i [
    <lisp: ''vec-get''>
    ^Memory at: (Memory at: v + 0) + (i * 8)
  ]
  SysRtBase class >> vecSet: v i: i x: x [
    <lisp: ''vec-set!''>
    ^Memory at: (Memory at: v + 0) + (i * 8) put: x
  ]
  SysRtBase class >> vecPush: v x: x [
    <lisp: ''vec-push!''>
    | n d |
    n := Memory at: v + 8.
    n = (Memory at: v + 16) ifTrue: [d := (self isRegionBlock: (Memory at: v + 0)) ifTrue: [self ralloc: 16 * (Memory at: v + 16)] ifFalse: [self xmalloc: 16 * (Memory at: v + 16)]. self memcpy: d src: (Memory at: v + 0) n: 8 * n. self free: (Memory at: v + 0). Memory at: v + 0 put: d. Memory at: v + 16 put: 2 * (Memory at: v + 16)].
    Memory at: (Memory at: v + 0) + (n * 8) put: x.
    Memory at: v + 8 put: n + 1.
    ^n
  ]
  SysRtBase class >> vecPop: v [
    <lisp: ''vec-pop!''>
    | n |
    n := (Memory at: v + 8) - 1.
    Memory at: v + 8 put: n.
    ^Memory at: (Memory at: v + 0) + (n * 8)
  ]
  SysRtBase class >> sbNew [
    <lisp: ''sb-new''>
    | b |
    b := self xmalloc: 24.
    Memory at: b + 16 put: 16.
    Memory at: b + 8 put: 0.
    Memory at: b + 0 put: (self xmalloc: 16).
    ^b
  ]
  SysRtBase class >> sbGrow: b need: need [
    <lisp: ''sb-grow!''>
    | n cap d |
    n := Memory at: b + 8.
    cap := Memory at: b + 16.
    (n + need) >= cap ifTrue: [[(n + need) >= cap] whileTrue: [cap := 2 * cap]. d := (self isRegionBlock: (Memory at: b + 0)) ifTrue: [self ralloc: cap] ifFalse: [self xmalloc: cap]. self memcpy: d src: (Memory at: b + 0) n: n. self free: (Memory at: b + 0). Memory at: b + 0 put: d. ^Memory at: b + 16 put: cap].
    ^0
  ]
  SysRtBase class >> rsbNew [
    <lisp: ''rsb-new''>
    | b |
    b := self ralloc: 24.
    Memory at: b + 16 put: 16.
    Memory at: b + 0 put: (self ralloc: 16).
    ^b
  ]
  SysRtBase class >> sbFree: b [
    <lisp: ''sb-free!''>
    self free: (Memory at: b + 0).
    ^self free: b
  ]
  SysRtBase class >> sbPutc: b c: c [
    <lisp: ''sb-putc!''>
    | n |
    n := Memory at: b + 8.
    (n + 1) = (Memory at: b + 16) ifTrue: [self sbGrow: b need: 1].
    Memory u8At: (Memory at: b + 0) + n put: c.
    Memory u8At: (Memory at: b + 0) + (n + 1) put: 0.
    Memory at: b + 8 put: n + 1.
    ^b
  ]
  SysRtBase class >> sbPutn: b p: p k: k [
    <lisp: ''sb-putn!''>
    | n |
    k > 0 ifTrue: [n := Memory at: b + 8. (n + k) >= (Memory at: b + 16) ifTrue: [self sbGrow: b need: k]. Memory copyTo: (Memory at: b + 0) + n from: p count: k. Memory u8At: (Memory at: b + 0) + (n + k) put: 0. Memory at: b + 8 put: n + k] ifFalse: [Memory u8At: (Memory at: b + 0) + (Memory at: b + 8) put: 0].
    ^b
  ]
  SysRtBase class >> sbPuts: b s: s [
    <lisp: ''sb-puts!''>
    ^self sbPutn: b p: s k: (Memory stringLength: s)
  ]
  SysRtBase class >> sbInt: b n: n [
    <lisp: ''sb-int!''>
    n < 0 ifTrue: [self sbPutc: b c: 45. n <= -10 ifTrue: [self sbUint: b n: (n quo: 10) negated]. ^self sbPutc: b c: 48 - (n rem: 10)].
    ^self sbUint: b n: n
  ]
  SysRtBase class >> sbUint: b n: n [
    <lisp: ''sb-uint!''>
    n >= 10 ifTrue: [self sbUint: b n: (n quo: 10)].
    self sbPutc: b c: 48 + (n rem: 10).
    ^b
  ]
  SysRtBase class >> sbStr: b [
    <lisp: ''sb-str''>
    ^Memory at: b + 0
  ]
  SysRtBase class >> sbLen: b [
    <lisp: ''sb-len''>
    ^Memory at: b + 8
  ]
  SysRtBase class >> strdup: s [
    <lisp: ''strdup''>
    | n |
    n := self strlen: s.
    ^self memcpy: (self xmalloc: n + 1) src: s n: n + 1
  ]
  SysRtBase class >> hashNew: mode [
    <lisp: ''hash-new''>
    | h |
    h := self xmalloc: 48.
    Memory at: h + 32 put: mode.
    self hashInit: h cap: 8.
    ^h
  ]
  SysRtBase class >> hashInit: h cap: cap [
    <lisp: ''hash-init!''>
    Memory at: h + 16 put: cap.
    Memory at: h + 24 put: 0.
    Memory at: h + 0 put: (self xmalloc: 8 * cap).
    Memory at: h + 8 put: (self xmalloc: 8 * cap).
    Memory at: h + 40 put: ((Memory at: h + 32) = 1 ifTrue: [self xmalloc: 8 * cap] ifFalse: [0]).
    ^Memory fill: (Memory at: h + 0) words: cap with: 0
  ]
  SysRtBase class >> hashOf: h k: k [
    <lisp: ''hash-of''>
    (Memory at: h + 32) = 1 ifTrue: [^Memory hash: k count: (Memory stringLength: k)].
    ^(k bitAnd: 4294967295) * 40503
  ]
  SysRtBase class >> hashSame: h a: a b: b [
    <lisp: ''hash-same''>
    (Memory at: h + 32) = 1 ifTrue: [^(self strcmp: a b: b) = 0].
    ^a = b
  ]
  SysRtBase class >> hashSlot: h k: k [
    <lisp: ''hash-slot''>
    | mask hv i done keys hashes c keys2 c2 |
    mask := (Memory at: h + 16) - 1.
    hv := self hashOf: h k: k.
    i := 0.
    done := 0.
    Lisp at: ''hash-last'' put: hv.
    i := ((Memory at: h + 32) = 1 ifTrue: [hv] ifFalse: [hv >>> 3]) bitAnd: mask.
    (Memory at: h + 32) = 1 ifTrue: [keys := Memory at: h + 0. hashes := Memory at: h + 40. [done not] whileTrue: [c := Memory at: keys + (i * 8). (c = 0 or: [(Memory at: hashes + (i * 8)) = hv and: [(self strcmp: c b: k) = 0]]) ifTrue: [done := 1] ifFalse: [i := (i + 1) bitAnd: mask]]] ifFalse: [keys2 := Memory at: h + 0. [done not] whileTrue: [c2 := Memory at: keys2 + (i * 8). (c2 = 0 or: [c2 = k]) ifTrue: [done := 1] ifFalse: [i := (i + 1) bitAnd: mask]]].
    ^i
  ]
  SysRtBase class >> hashHas: h k: k [
    <lisp: ''hash-has''>
    ^(Memory at: (Memory at: h + 0) + ((self hashSlot: h k: k) * 8)) ~= 0
  ]
  SysRtBase class >> hashGet: h k: k [
    <lisp: ''hash-get''>
    | i |
    i := self hashSlot: h k: k.
    (Memory at: (Memory at: h + 0) + (i * 8)) ifTrue: [^Memory at: (Memory at: h + 8) + (i * 8)].
    ^0
  ]
  SysRtBase class >> hashPut: h k: k v: v [
    <lisp: ''hash-put!''>
    | i |
    i := self hashSlot: h k: k.
    (Memory at: (Memory at: h + 0) + (i * 8)) = 0 ifTrue: [Memory at: h + 24 put: (Memory at: h + 24) + 1. Memory at: (Memory at: h + 0) + (i * 8) put: k. (Memory at: h + 32) = 1 ifTrue: [Memory at: (Memory at: h + 40) + (i * 8) put: (Lisp at: ''hash-last'')]].
    Memory at: (Memory at: h + 8) + (i * 8) put: v.
    (2 * (Memory at: h + 24)) > (Memory at: h + 16) ifTrue: [self hashGrow: h].
    ^v
  ]
  SysRtBase class >> hashGrow: h [
    <lisp: ''hash-grow!''>
    | ok ov oh n i |
    ok := Memory at: h + 0.
    ov := Memory at: h + 8.
    oh := Memory at: h + 40.
    n := Memory at: h + 16.
    i := 0.
    self hashInit: h cap: 2 * n.
    [i < n] whileTrue: [(Memory at: ok + (i * 8)) ifTrue: [self hashPut: h k: (Memory at: ok + (i * 8)) v: (Memory at: ov + (i * 8))]. i := i + 1].
    self free: ok.
    self free: ov.
    ^self free: oh
  ]
  SysRtBase class >> hashRemove: h k: k [
    <lisp: ''hash-remove!''>
    | i mask j kk vv |
    i := self hashSlot: h k: k.
    mask := (Memory at: h + 16) - 1.
    (Memory at: (Memory at: h + 0) + (i * 8)) = 0 ifTrue: [^0].
    j := (i + 1) bitAnd: mask.
    Memory at: (Memory at: h + 0) + (i * 8) put: 0.
    Memory at: h + 24 put: (Memory at: h + 24) - 1.
    [(Memory at: (Memory at: h + 0) + (j * 8)) ~= 0] whileTrue: [kk := Memory at: (Memory at: h + 0) + (j * 8). vv := Memory at: (Memory at: h + 8) + (j * 8). Memory at: (Memory at: h + 0) + (j * 8) put: 0. Memory at: h + 24 put: (Memory at: h + 24) - 1. self hashPut: h k: kk v: vv. j := (j + 1) bitAnd: mask].
    ^1
  ]
  SysRtBase class >> hashCount: h [
    <lisp: ''hash-count''>
    ^Memory at: h + 24
  ]
  SysRtBase class >> intern: s [
    <lisp: ''intern''>
    | k c |
    (Lisp at: ''symtab'') = 0 ifTrue: [Lisp at: ''symtab'' put: (self hashNew: 1)].
    k := Memory at: (Memory at: (Lisp at: ''symtab'') + 0) + ((self hashSlot: (Lisp at: ''symtab'') k: s) * 8).
    k ifTrue: [^k].
    c := self strdup: s.
    self hashPut: (Lisp at: ''symtab'') k: c v: c.
    ^c
  ]
  SysRtBase class >> methPrim: m [
    <inline>
    <arg: #m type: ''Oop''>
    ^self intVal: (self oopAt: m i: 7)
  ]
  SysRtBase class >> isFrozen: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(self isPtr: o) and: [(Memory at: o + 16) bitAnd: 8]
  ]
  SysRtBase class >> methCode: m [
    <inline>
    <arg: #m type: ''Oop''>
    <returns: ''Oop''>
    ^self oopAt: m i: 4
  ]
  SysRtBase class >> methOwner: m [
    <inline>
    <arg: #m type: ''Oop''>
    <returns: ''Oop''>
    ^self oopAt: m i: 6
  ]
  SysRtBase class >> argSlot: argc i: i [
    <inline>
    ^(Lisp at: ''ip-sp'') - ((argc - i) + 1)
  ]
  SysRtBase class >> push: v [
    <arg: #v type: ''Oop''>
    self ctxAtPut: (Lisp at: ''ip-ctx'') i: (Lisp at: ''ip-sp'') v: v.
    Lisp at: ''ip-sp'' put: (Lisp at: ''ip-sp'') + 1
  ]
  SysRtBase class >> barrier: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^((Memory at: o + 16) bitAnd: 72) ifTrue: [Lisp call: ''barrier-hit!'' with: o] ifFalse: [0]
  ]
  SysRtBase class >> oopSize: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(Memory at: o + 16) >> 8
  ]
  SysRtBase class >> methNargs: m [
    <inline>
    <arg: #m type: ''Oop''>
    ^self intVal: (self oopAt: m i: 0)
  ]
  SysRtBase class >> methNtemps: m [
    <inline>
    <arg: #m type: ''Oop''>
    ^self intVal: (self oopAt: m i: 1)
  ]
  SysRtBase class >> isYoung: v [
    <inline>
    <arg: #v type: ''Oop''>
    ^(v >= (Lisp at: ''nur-lo'')) and: [(v < (Lisp at: ''nur-hi'')) and: [self isPtr: v]]
  ]
  SysRtBase class >> oopClass: o [
    <inline>
    <arg: #o type: ''Oop''>
    <returns: ''Oop''>
    ^(o bitAnd: 3) = 0 ifTrue: [(Memory at: o) as: ''Oop''] ifFalse: [(o bitAnd: 1) = 1 ifTrue: [Lisp at: ''cls-smallint''] ifFalse: [Lisp at: ''cls-smallfloat'']]
  ]
  SysRtBase class >> oopByteAtPut: o i: i v: v [
    <inline>
    <arg: #o type: ''Oop''>
    ^Memory u8At: (o + 24) + i put: v
  ]
  SysRtBase class >> methStack: m [
    <inline>
    <arg: #m type: ''Oop''>
    ^self intVal: (self oopAt: m i: 2)
  ]
  SysRtBase class >> isFitsInt: r [
    <inline>
    ^((r << 1) >> 1) = r
  ]
  SysRtBase class >> isImm: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^o bitAnd: 3
  ]
  SysRtBase class >> oopFmt: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(Memory at: o + 16) bitAnd: 3
  ]
  SysRtBase class >> oopAt: o i: i [
    <inline>
    <arg: #o type: ''Oop''>
    <returns: ''Oop''>
    ^(Memory at: o + ((i + 3) * 8)) as: ''Oop''
  ]
  SysRtBase class >> methLits: m [
    <inline>
    <arg: #m type: ''Oop''>
    <returns: ''Oop''>
    ^self oopAt: m i: 3
  ]
  SysRtBase class >> oopAtPut: o i: i v: v [
    <inline>
    <barrier>
    <arg: #o type: ''Oop''>
    <arg: #v type: ''Oop''>
    | p |
    p := o + (24 + (8 * i)).
    Memory at: p put: v.
    ^Lisp call: ''wb-at!'' with: o with: p with: v
  ]
  SysRtBase class >> fwd: v [
    <inline>
    <arg: #v type: ''Oop''>
    <returns: ''Oop''>
    ^(Lisp at: ''fwd-live'') ifTrue: [(Lisp call: ''fwd-chase'' with: v) as: ''Oop''] ifFalse: [v]
  ]
  SysRtBase class >> stBool: b [
    <inline>
    <returns: ''Oop''>
    ^b ifTrue: [Lisp at: ''st-true''] ifFalse: [Lisp at: ''st-false'']
  ]
  SysRtBase class >> isPtr: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(o bitAnd: 3) not
  ]
  SysRtBase class >> isInt: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^o bitAnd: 1
  ]
  SysRtBase class >> oopByteAt: o i: i [
    <inline>
    <arg: #o type: ''Oop''>
    ^Memory u8At: (o + 24) + i
  ]
  SysRtBase class >> ctxAtPut: o i: i v: v [
    <inline>
    <barrier>
    <arg: #o type: ''Oop''>
    <arg: #v type: ''Oop''>
    ^Memory at: o + ((i + 3) * 8) put: v
  ]
  SysRtBase class >> methSel: m [
    <inline>
    <arg: #m type: ''Oop''>
    <returns: ''Oop''>
    ^self oopAt: m i: 5
  ]
  SysRtBase class >> max: a b: b [
    <inline>
    ^a > b ifTrue: [a] ifFalse: [b]
  ]
  SysRtBase class >> isFwdReplaced: v [
    <inline>
    <arg: #v type: ''Oop''>
    ^(self isPtr: v) and: [(Memory at: v + 16) bitAnd: 32]
  ]
  SysRtBase class >> intVal: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^o >> 1
  ]
  SysRtBase class >> arg: argc i: i [
    <inline>
    <returns: ''Oop''>
    ^self oopAt: (Lisp at: ''ip-ctx'') i: (self argSlot: argc i: i)
  ]
  SysRtBase class >> min: a b: b [
    <inline>
    ^a < b ifTrue: [a] ifFalse: [b]
  ]
  SysRtBase class >> isFloat: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(o bitAnd: 7) = 2
  ]
  SysRtBase class >> stInt: n [
    <inline>
    <returns: ''Oop''>
    ^((n << 1) bitOr: 1) as: ''Oop''
  ]
  SysRtBase class >> primReturn: argc v: v [
    <inline>
    <arg: #v type: ''Oop''>
    Lisp at: ''ip-sp'' put: (Lisp at: ''ip-sp'') - (argc + 1).
    self push: v.
    ^1
  ]
  SysRtBase class >> regionChunk [ <constant> ^65536 ]
  SysRtBase class >> sbReset: b [
    <lisp: ''sb-reset!''>
    Memory at: b + 8 put: 0.
    Memory u8At: (Memory at: b + 0) + 0 put: 0.
    ^b
  ]
  SysRtBase class >> digitValue: c [
    <lisp: ''digit-value''>
    (self isDigit: c) ifTrue: [^c - 48].
    (self isUpper: c) ifTrue: [^10 + (c - 65)].
    (self isLower: c) ifTrue: [^10 + (c - 97)].
    ^99
  ]
  SysRtBase class >> isDigit: c [
    <lisp: ''digit?''>
    ^c >= 48 and: [c <= 57]
  ]
  SysRtBase class >> isUpper: c [
    <lisp: ''upper?''>
    ^c >= 65 and: [c <= 90]
  ]
  SysRtBase class >> isLower: c [
    <lisp: ''lower?''>
    ^c >= 97 and: [c <= 122]
  ]

  "petites fonctions que le Lisp inline (10-object, 15-gc, 30-interp, 40-prims) : une vraie fonction
   de l''objet pour chacune (objet fermé, étape 10h-5) ; le code des modules garde ses copies en ligne"
  "point sûr de chaque envoi (15-gc.lisp) : dans le module de base pour être inliné par tous les
   modules (Lisp call: d une fonction <inline>), comme le Lisp le faisait"
  SysRtBase class >> gcCheck [
    <lisp: ''gc-check!''>
    <inline>
    (Lisp at: ''om-free'') > (Lisp at: ''om-mark'') ifTrue: [Lisp call: ''gc-check-slow!''].
    ^0
  ]
  SysRtBase class >> intP: o [
    <lisp: ''int?''>
    <arg: #o type: ''Oop''>
    ^o bitAnd: 1
  ]
  SysRtBase class >> stIntOf: n [
    <lisp: ''st-int''>
    <returns: ''Oop''>
    ^((n << 1) bitOr: 1) as: ''Oop''
  ]
  SysRtBase class >> intValOf: o [
    <lisp: ''int-val''>
    <arg: #o type: ''Oop''>
    ^o >> 1
  ]
  SysRtBase class >> immP: o [
    <lisp: ''imm?''>
    <arg: #o type: ''Oop''>
    ^o bitAnd: 3
  ]
  SysRtBase class >> ptrP: o [
    <lisp: ''ptr?''>
    <arg: #o type: ''Oop''>
    ^(o bitAnd: 3) not
  ]
  SysRtBase class >> floatP: o [
    <lisp: ''float?''>
    <arg: #o type: ''Oop''>
    ^(o bitAnd: 7) = 2
  ]
  SysRtBase class >> oopSizeOf: o [
    <lisp: ''oop-size''>
    <arg: #o type: ''Oop''>
    ^(Memory at: o + 16) >> 8
  ]
  SysRtBase class >> oopFmtOf: o [
    <lisp: ''oop-fmt''>
    <arg: #o type: ''Oop''>
    ^(Memory at: o + 16) bitAnd: 3
  ]
  SysRtBase class >> oopAtOf: o i: i [
    <lisp: ''oop-at''>
    <arg: #o type: ''Oop''>
    <returns: ''Oop''>
    ^(Memory at: o + ((i + 3) * 8)) as: ''Oop''
  ]
  SysRtBase class >> ctxAtOf: o i: i put: v [
    <lisp: ''ctx-at-put!''>
    <barrier>
    <arg: #o type: ''Oop''>
    <arg: #v type: ''Oop''>
    ^Memory at: o + ((i + 3) * 8) put: v
  ]
  SysRtBase class >> oopByteAtOf: o i: i [
    <lisp: ''oop-byte-at''>
    <arg: #o type: ''Oop''>
    ^Memory u8At: o + (24 + i)
  ]
  SysRtBase class >> oopByteAtOf: o i: i put: v [
    <lisp: ''oop-byte-at-put!''>
    <arg: #o type: ''Oop''>
    ^Memory u8At: o + (24 + i) put: v
  ]
  SysRtBase class >> fwdReplacedP: v [
    <lisp: ''fwd-replaced?''>
    <arg: #v type: ''Oop''>
    ^((v bitAnd: 3) not) and: [(Memory at: v + 16) bitAnd: 32]
  ]
  SysRtBase class >> fwdOf: v [
    <lisp: ''fwd''>
    <arg: #v type: ''Oop''>
    <returns: ''Oop''>
    ^(Lisp at: ''fwd-live'') ifTrue: [(Lisp call: ''fwd-chase'' with: v) as: ''Oop''] ifFalse: [v]
  ]
  SysRtBase class >> youngP: v [
    <lisp: ''young?''>
    <arg: #v type: ''Oop''>
    ^(v >= (Lisp at: ''nur-lo'')) and: [(v < (Lisp at: ''nur-hi'')) and: [(v bitAnd: 3) not]]
  ]
  SysRtBase class >> pushOf: v [
    <lisp: ''push!''>
    <barrier>
    <arg: #v type: ''Oop''>
    Memory at: (Lisp at: ''ip-ctx'') + (((Lisp at: ''ip-sp'') + 3) * 8) put: v.
    Lisp at: ''ip-sp'' put: (Lisp at: ''ip-sp'') + 1
  ]
  SysRtBase class >> primReturnOf: argc v: v [
    <lisp: ''prim-return!''>
    <arg: #v type: ''Oop''>
    Lisp at: ''ip-sp'' put: (Lisp at: ''ip-sp'') - (argc + 1).
    self pushOf: v.
    ^1
  ]
  SysRtBase class >> stBoolOf: b [
    <lisp: ''st-bool''>
    <returns: ''Oop''>
    ^b ifTrue: [(Lisp at: ''st-true'')] ifFalse: [(Lisp at: ''st-false'')]
  ]
  SysRtBase class >> argSlotOf: argc i: i [
    <lisp: ''arg-slot''>
    ^(Lisp at: ''ip-sp'') - ((argc - i) + 1)
  ]
  SysRtBase class >> argOf: argc i: i [
    <lisp: ''arg!''>
    <returns: ''Oop''>
    ^self oopAtOf: (Lisp at: ''ip-ctx'') i: (self argSlotOf: argc i: i)
  ]
  SysRtBase class >> maxOf: a b: b [
    <lisp: ''max''>
    ^a > b ifTrue: [a] ifFalse: [b]
  ]
  SysRtBase class >> methNargsOf: m [
    <lisp: ''meth-nargs''>
    <arg: #m type: ''Oop''>
    ^(Memory at: m + 24) >> 1
  ]
  SysRtBase class >> methNtempsOf: m [
    <lisp: ''meth-ntemps''>
    <arg: #m type: ''Oop''>
    ^(Memory at: m + 32) >> 1
  ]
  SysRtBase class >> methStackOf: m [
    <lisp: ''meth-stack''>
    <arg: #m type: ''Oop''>
    ^(Memory at: m + 40) >> 1
  ]
  SysRtBase class >> methLitsOf: m [
    <lisp: ''meth-lits''>
    <arg: #m type: ''Oop''>
    <returns: ''Oop''>
    ^(Memory at: m + 48) as: ''Oop''
  ]
  SysRtBase class >> methCodeOf: m [
    <lisp: ''meth-code''>
    <arg: #m type: ''Oop''>
    <returns: ''Oop''>
    ^(Memory at: m + 56) as: ''Oop''
  ]
  SysRtBase class >> methSelOf: m [
    <lisp: ''meth-sel''>
    <arg: #m type: ''Oop''>
    <returns: ''Oop''>
    ^(Memory at: m + 64) as: ''Oop''
  ]
  SysRtBase class >> methOwnerOf: m [
    <lisp: ''meth-owner''>
    <arg: #m type: ''Oop''>
    <returns: ''Oop''>
    ^(Memory at: m + 72) as: ''Oop''
  ]
  SysRtBase class >> methPrimOf: m [
    <lisp: ''meth-prim''>
    <arg: #m type: ''Oop''>
    ^(Memory at: m + 80) >> 1
  ]
]' ]
  "émetteur direct du JIT des méthodes (étape 10f) : texte d'une traduction lu, plié, assemblé, ajouté par CODE_APPEND"
  SysRuntime class >> asmSource [ ^'SysModule subclass: SysRtAsm [
  "Émetteur direct du JIT des méthodes (épique #299, étape 10f) : la traduction (st/31-stjit.lisp,
   SysRtJit : une fonction stjit-fN, sous-ensemble fixe de formes), reçue en flot de jetons pendant
   que le générateur l''écrit, est lue, pliée et assemblée ici, puis ajouté au code de la VM par CODE_APPEND, sans le service de
   compilation de la VM (op 66). Même code, octet pour octet, que ce service pour une unité de
   ligne 0 (ni inlining ni globales pliées : seul le pliage des constantes) : mêmes règles que
   src/lang/lc (20-analyze, 30-opt, 40-codegen). Tout ce qui sert le temps d''une traduction est
   dans l''arène ouverte par unit ; une forme ou un nom inconnus rendent -1 (la méthode reste
   alors à l''interpréteur). Le texte n''est gardé (Txt) que pour la mise au point (stjit-dump) et
   le texte refusé de la voie 3."
  Txt := 0.
  TxtOn := 0.
  TokS := 0.
  TokP := 0.
  TokN := 0.
  Cur := 0.
  Frags := 0.
  Tb := 0.
  TN := 0.
  TCap := 0.
  Pend := 0.
  PendN := 0.
  PI := 0.
  PV := 0.
  UBuf := 0.
  UN := 0.
  Pool := 0.
  PoolN := 0.
  SOn := 0.
  SErr := 0.
  Jmps := 0.
  UBase := 0.
  UList := 0.
  UK := 0.
  JN := 0.
  Err := 0.
  Labels := 0.
  LabN := 0.
  LabCap := 0.
  Binds := 0.
  BN := 0.
  Stk := 0.
  Sp := 0.
  Heap := 0.
  HeapEnd := 0.
  NLocals := 0.
  Tab := 0.
  N := 0.
  Cap := 0.
  Origin := 0.
  Body := 0.
  Code := 0.
  "--- nœuds : genre, a, b, c, d, liste (genres et champs de src/lang/lc/20-analyze.lisp)"
  "arène de la traduction : morceaux pris dans l''arène ouverte (ralloc), pointeur qui avance"
  SysRtAsm class >> alloc: n [
    | p m |
    Heap + n > HeapEnd ifTrue: [
      m := n < 65536 ifTrue: [65536] ifFalse: [n].
      Heap := SysRtBase ralloc: m.
      HeapEnd := Heap + m].
    p := Heap.
    Heap := Heap + n.
    ^p
  ]
  "liste : [n][éléments…], les éléments empilés depuis mark (pile des listes en cours)"
  SysRtAsm class >> listFrom: mark [
    | n v |
    n := Sp - mark.
    v := self alloc: 8 * (n + 1).
    Memory at: v put: n.
    SysRtBase memcpy: v + 8 src: Stk + (8 * mark) n: 8 * n.
    Sp := mark.
    ^v
  ]
  SysRtAsm class >> stkPush: x [
    Sp >= 4096 ifTrue: [^self fail].
    Memory at: Stk + (8 * Sp) put: x.
    Sp := Sp + 1.
    ^0
  ]
  SysRtAsm class >> node: k a: a b: b c: c [
    | e |
    e := self alloc: 48.
    Memory at: e put: k.
    Memory at: e + 8 put: a.
    Memory at: e + 16 put: b.
    Memory at: e + 24 put: c.
    Memory at: e + 32 put: 0.
    Memory at: e + 40 put: 0.
    ^e
  ]
  SysRtAsm class >> node: k xs: xs [
    | e |
    e := self node: k a: 0 b: 0 c: 0.
    Memory at: e + 40 put: xs.
    ^e
  ]
  SysRtAsm class >> set: e a: v [
    Memory at: e + 8 put: v.
    ^e
  ]
  SysRtAsm class >> minInt [ ^1 << 63 ]
  SysRtAsm class >> int: v [ ^self node: 2 a: v b: 0 c: 0 ]
  SysRtAsm class >> ek: e [ ^Memory at: e ]
  SysRtAsm class >> ea: e [ ^Memory at: e + 8 ]
  SysRtAsm class >> eb: e [ ^Memory at: e + 16 ]
  SysRtAsm class >> ec: e [ ^Memory at: e + 24 ]
  SysRtAsm class >> ed: e [ ^Memory at: e + 32 ]
  SysRtAsm class >> exs: e [ ^Memory at: e + 40 ]
  SysRtAsm class >> len: v [ ^Memory at: v ]
  SysRtAsm class >> at: v i: i [ ^Memory at: v + 8 + (8 * i) ]
  SysRtAsm class >> isInt: e v: v [ ^(Memory at: e) = 2 and: [(Memory at: e + 8) = v] ]
  SysRtAsm class >> isInt: e [ ^(Memory at: e) = 2 ]
  SysRtAsm class >> fail [
    Err := 1.
    ^0
  ]
  "--- table des symboles (adressage ouvert, 2048 cases de 3 mots : texte, longueur, valeur) :
   fonctions du runtime (entrée × 4), globales (adresse × 4 + 1), mots des formes (code × 4 + 2),
   locaux liés (case × 4 + 3), noms connus sans liaison (-1) ; un nom entré n''en sort plus (texte
   copié dans Pool) : les noms des fragments et des locaux, en nombre borné"
  SysRtAsm class >> slotOf: p n: n [
    | i s k |
    i := (Memory hash: p count: n) bitAnd: 2047.
    k := 0.
    [k < 2048] whileTrue: [
      s := Tab + (24 * i).
      ((Memory at: s) = 0 or: [(Memory at: s + 8) = n and: [(Memory compare: (Memory at: s) with: p count: n) = 0]]) ifTrue: [^s].
      i := (i + 1) bitAnd: 2047.
      k := k + 1].
    ^0
  ]
  "case du nom, entrée sans liaison s''il le faut (texte copié) ; 0 : table pleine"
  SysRtAsm class >> intern: p n: n [
    | s q |
    s := self slotOf: p n: n.
    s = 0 ifTrue: [^0].
    (Memory at: s) = 0 ifTrue: [
      PoolN + n > 4096 ifTrue: [Pool := SysRtBase xmalloc: 4096. PoolN := 0].
      q := Pool + PoolN.
      Memory copyTo: q from: p count: n.
      PoolN := PoolN + n.
      Memory at: s put: q.
      Memory at: s + 8 put: n.
      Memory at: s + 16 put: -1].
    ^s
  ]
  SysRtAsm class >> put: str v: v [
    Memory at: (self intern: str n: (Memory stringLength: str)) + 16 put: v.
    ^0
  ]
  SysRtAsm class >> fn: str at: a [ ^self put: str v: a * 4 ]
  SysRtAsm class >> global: str at: a [ ^self put: str v: a * 4 + 1 ]
  SysRtAsm class >> word: str code: k [ ^self put: str v: k * 4 + 2 ]
  "codes des mots : 1 set!, 2 if, 3 cond, 4 while, 5 begin, 6 let, 7 and, 8 or, 9 not, 10 return,
   11 load, 12 store, 13 sti, 14 cli, 15 irq-wanted, 16 define, 17 else, 18 u8 ; 20 + rang d''une
   opération binaire (lc-binop-syms : + - * / mod & | ^ << >> >>> = != > >= < <=) ; 40 + rang d''une
   opération avec dépassement (+? -? *?)"
  SysRtAsm class >> table [
    Tab ifTrue: [^Tab].
    Tab := SysRtBase xmalloc: 24 * 2048.
    Stk := SysRtBase xmalloc: 8 * 4096.
    Binds := SysRtBase xmalloc: 8 * 4096.
    Jmps := SysRtBase xmalloc: 8 * 4096.
    Frags := SysRtBase xmalloc: 8 * 4096.
    TCap := 4096.
    Tb := SysRtBase xmalloc: 8 * TCap.
    Pend := SysRtBase xmalloc: 64.
    UBase := SysRtBase xmalloc: 4096.
    UBuf := UBase.
    UList := SysRtBase xmalloc: 8 * 64.
    Pool := SysRtBase xmalloc: 4096.
    PoolN := 0.
    self word: ''set!'' code: 1.
    self word: ''if'' code: 2.
    self word: ''cond'' code: 3.
    self word: ''while'' code: 4.
    self word: ''begin'' code: 5.
    self word: ''let'' code: 6.
    self word: ''and'' code: 7.
    self word: ''or'' code: 8.
    self word: ''not'' code: 9.
    self word: ''return'' code: 10.
    self word: ''load'' code: 11.
    self word: ''store'' code: 12.
    self word: ''sti'' code: 13.
    self word: ''cli'' code: 14.
    self word: ''irq-wanted'' code: 15.
    self word: ''define'' code: 16.
    self word: ''else'' code: 17.
    self word: ''u8'' code: 18.
    self word: ''+'' code: 20.
    self word: ''-'' code: 21.
    self word: ''*'' code: 22.
    self word: ''/'' code: 23.
    self word: ''mod'' code: 24.
    self word: ''&'' code: 25.
    self word: ''|'' code: 26.
    self word: ''^'' code: 27.
    self word: ''<<'' code: 28.
    self word: ''>>'' code: 29.
    self word: ''>>>'' code: 30.
    self word: ''='' code: 31.
    self word: ''!='' code: 32.
    self word: ''>'' code: 33.
    self word: ''>='' code: 34.
    self word: ''<'' code: 35.
    self word: ''<='' code: 36.
    self word: ''+?'' code: 40.
    self word: ''-?'' code: 41.
    self word: ''*?'' code: 42.
    self fn: ''stjit-send!'' at: (Lisp addressOf: ''stjit-send!'').
    self fn: ''stjit-special!'' at: (Lisp addressOf: ''stjit-special!'').
    self fn: ''stjit-nonbool!'' at: (Lisp addressOf: ''stjit-nonbool!'').
    self fn: ''stjit-int-slow!'' at: (Lisp addressOf: ''stjit-int-slow!'').
    self fn: ''stjit-zone'' at: (Lisp addressOf: ''stjit-zone'').
    self fn: ''finish-return!'' at: (Lisp addressOf: ''finish-return!'').
    self fn: ''attempt-to-assign!'' at: (Lisp addressOf: ''attempt-to-assign!'').
    self fn: ''gc-check!'' at: (Lisp addressOf: ''gc-check!'').
    self fn: ''oop-alloc'' at: (Lisp addressOf: ''oop-alloc'').
    self fn: ''oop-class'' at: (Lisp addressOf: ''oop-class'').
    self fn: ''wb-at!'' at: (Lisp addressOf: ''wb-at!'').
    self fn: ''fwd-same?'' at: (Lisp addressOf: ''fwd-same?'').
    self fn: ''barrier-hit!'' at: (Lisp addressOf: ''barrier-hit!'').
    self fn: ''ctx-touch!'' at: (Lisp addressOf: ''ctx-touch!'').
    self fn: ''ctx-escape-chain!'' at: (Lisp addressOf: ''ctx-escape-chain!'').
    self fn: ''op-h-return-home'' at: (Lisp addressOf: ''op-h-return-home'').
    self fn: ''opt-ivar-at'' at: (Lisp addressOf: ''opt-ivar-at'').
    self fn: ''opt-ivar-at-put!'' at: (Lisp addressOf: ''opt-ivar-at-put!'').
    self fn: ''prim-int'' at: (Lisp addressOf: ''prim-int'').
    self global: ''ip-ctx'' at: (Lisp addressOf: ''ip-ctx'').
    self global: ''ip-pc'' at: (Lisp addressOf: ''ip-pc'').
    self global: ''ip-sp'' at: (Lisp addressOf: ''ip-sp'').
    self global: ''ip-lits'' at: (Lisp addressOf: ''ip-lits'').
    self global: ''ip-jit'' at: (Lisp addressOf: ''ip-jit'').
    self global: ''gc-moves'' at: (Lisp addressOf: ''gc-moves'').
    self global: ''stjit-arena'' at: (Lisp addressOf: ''stjit-arena'').
    self global: ''prof-on'' at: (Lisp addressOf: ''prof-on'').
    self global: ''prof-counting'' at: (Lisp addressOf: ''prof-counting'').
    self global: ''step-proc'' at: (Lisp addressOf: ''step-proc'').
    self global: ''fwd-live'' at: (Lisp addressOf: ''fwd-live'').
    self global: ''mc-epoch'' at: (Lisp addressOf: ''mc-epoch'').
    self global: ''sp-cache'' at: (Lisp addressOf: ''sp-cache'').
    self global: ''st-nil'' at: (Lisp addressOf: ''st-nil'').
    self global: ''st-true'' at: (Lisp addressOf: ''st-true'').
    self global: ''st-false'' at: (Lisp addressOf: ''st-false'').
    self global: ''cls-smallint'' at: (Lisp addressOf: ''cls-smallint'').
    self global: ''cls-smallfloat'' at: (Lisp addressOf: ''cls-smallfloat'').
    self global: ''cls-block'' at: (Lisp addressOf: ''cls-block'').
    ^Tab
  ]
  "--- flot de jetons : SysRtJit écrit la traduction par fragments (sj:, sjn:) ; chaque fragment
   littéral est découpé en jetons une seule fois (cache par adresse, texte comparé), le nombre et
   les bouts de nom collés de part et d''autre d''un fragment se recollent ici. Jeton (mot) : 0 fin,
   1 (, 2 ), case de la table (adresse alignée), n << 3 + 4 entier, p + 5 nom hors de la table
   ([n][octets] dans UBuf), p + 6 grand entier ([valeur] dans UBuf)"
  SysRtAsm class >> isSym: c [ ^c > 41 or: [c > 32 and: [c < 40]] ]
  "texte d''un nom ou d''un nombre : son jeton ; 0 et SErr si un tampon déborde"
  SysRtAsm class >> atomToken: p n: n [
    | i neg v c s u |
    i := 0.
    neg := 0.
    ((Memory u8At: p) = 45 and: [n > 1]) ifTrue: [neg := 1. i := 1].
    ((Memory u8At: p + i) >= 48 and: [(Memory u8At: p + i) <= 57]) ifTrue: [
      v := 0.
      [i < n] whileTrue: [
        c := Memory u8At: p + i.
        (c >= 48 and: [c <= 57]) ifFalse: [SErr := 1. ^0].
        v := neg ifTrue: [v * 10 - (c - 48)] ifFalse: [v * 10 + (c - 48)].
        i := i + 1].
      ^self intToken: v].
    s := self slotOf: p n: n.
    (s ~= 0 and: [(Memory at: s) ~= 0]) ifTrue: [^s].
    UN + n + 16 > 4096 ifTrue: [self moreU].
    SErr ifTrue: [^0].
    u := UBuf + UN.
    Memory at: u put: n.
    Memory copyTo: u + 8 from: p count: n.
    UN := UN + (((n + 15) >> 3) << 3).
    ^u + 5
  ]
  SysRtAsm class >> intToken: v [
    | u |
    (v < (1 << 59) and: [v > (0 - (1 << 59))]) ifTrue: [^(v << 3) + 4].
    UN + 8 > 4096 ifTrue: [self moreU].
    SErr ifTrue: [^0].
    u := UBuf + UN.
    Memory at: u put: v.
    UN := UN + 8.
    ^u + 6
  ]
  SysRtAsm class >> grow [
    | nb |
    nb := SysRtBase xmalloc: 16 * TCap.
    Memory copyTo: nb from: Tb count: 8 * TCap.
    SysRtBase free: Tb.
    Tb := nb.
    TCap := 2 * TCap.
    ^0
  ]
  "nouveau morceau de UBuf (les noms hors de la table de la traduction en cours y restent), rendu
   au début de la suivante"
  SysRtAsm class >> moreU [
    UK >= 64 ifTrue: [SErr := 1. ^0].
    UBuf := SysRtBase xmalloc: 4096.
    Memory at: UList + (8 * UK) put: UBuf.
    UK := UK + 1.
    UN := 0.
    ^0
  ]
  SysRtAsm class >> emitToken: t [
    TN >= TCap ifTrue: [self grow].
    Memory at: Tb + (8 * TN) put: t.
    TN := TN + 1.
    ^0
  ]
  "jeton du nom ou du nombre en attente"
  SysRtAsm class >> flush [
    PI ifTrue: [PI := 0. ^self emitToken: (self intToken: PV)].
    PendN > 0 ifTrue: [self emitToken: (self atomToken: Pend n: PendN). PendN := 0].
    ^0
  ]
  "octets collés au nom en attente"
  SysRtAsm class >> pend: p n: n [
    PI ifTrue: [PI := 0. self pendInt: PV].
    PendN + n > 64 ifTrue: [SErr := 1. ^0].
    Memory copyTo: Pend + PendN from: p count: n.
    PendN := PendN + n.
    ^0
  ]
  SysRtAsm class >> pendInt: v [
    | d q i r |
    v < 0 ifTrue: [PendN + 1 > 64 ifTrue: [SErr := 1. ^0]. Memory u8At: Pend + PendN put: 45. PendN := PendN + 1].
    d := 0.
    q := v.
    [d = 0 or: [q ~= 0]] whileTrue: [d := d + 1. q := q quo: 10].
    PendN + d > 64 ifTrue: [SErr := 1. ^0].
    q := v.
    i := d - 1.
    [i >= 0] whileTrue: [r := q rem: 10. r < 0 ifTrue: [r := 0 - r]. Memory u8At: Pend + PendN + i put: 48 + r. q := q quo: 10. i := i - 1].
    PendN := PendN + d.
    ^0
  ]
  "découpage d''un fragment : [adresse][longueur][copie][gauche][début droite][droite][tout][n][jetons…]"
  SysRtAsm class >> cut: s n: n [
    | f cp i a l t m |
    m := 0.
    i := 0.
    [i < n] whileTrue: [(Memory u8At: s + i) <= 41 ifTrue: [m := m + 1]. i := i + 1].
    f := SysRtBase xmalloc: 64 + (8 * m) + n + 1.
    cp := f + 64 + (8 * m).
    Memory copyTo: cp from: s count: n.
    Memory at: f put: s.
    Memory at: f + 8 put: n.
    Memory at: f + 16 put: cp.
    i := 0.
    [i < n and: [self isSym: (Memory u8At: cp + i)]] whileTrue: [i := i + 1].
    Memory at: f + 24 put: i.
    i = n ifTrue: [Memory at: f + 48 put: 1. ^f].
    t := 0.
    [i < n] whileTrue: [
      l := Memory u8At: cp + i.
      l <= 32
        ifTrue: [i := i + 1]
        ifFalse: [
          l = 40 ifTrue: [Memory at: f + 64 + (8 * t) put: 1. t := t + 1. i := i + 1] ifFalse: [
          l = 41 ifTrue: [Memory at: f + 64 + (8 * t) put: 2. t := t + 1. i := i + 1] ifFalse: [
            a := i.
            [i < n and: [self isSym: (Memory u8At: cp + i)]] whileTrue: [i := i + 1].
            i = n
              ifTrue: [Memory at: f + 32 put: a. Memory at: f + 40 put: i - a]
              ifFalse: [
                ((Memory u8At: cp + a) >= 48 and: [(Memory u8At: cp + a) <= 57])
                  ifTrue: [Memory at: f + 64 + (8 * t) put: (self atomToken: cp + a n: i - a)]
                  ifFalse: [
                    ((Memory u8At: cp + a) = 45 and: [i - a > 1 and: [(Memory u8At: cp + a + 1) >= 48 and: [(Memory u8At: cp + a + 1) <= 57]]])
                      ifTrue: [Memory at: f + 64 + (8 * t) put: (self atomToken: cp + a n: i - a)]
                      ifFalse: [Memory at: f + 64 + (8 * t) put: (self intern: cp + a n: i - a)]].
                (Memory at: f + 64 + (8 * t)) = 0 ifTrue: [Memory at: f + 48 put: 2].
                ((Memory at: f + 64 + (8 * t)) bitAnd: 7) >= 5 ifTrue: [Memory at: f + 48 put: 2].
                t := t + 1]]]]].
    Memory at: f + 56 put: t.
    ^f
  ]
  "fragment écrit par SysRtJit sj:"
  SysRtAsm class >> frag: s [
    <lisp: ''stjit-asm-frag''>
    | n h f |
    SOn ifFalse: [^0].
    TxtOn ifTrue: [SysRtBase sbPuts: Txt s: s].
    n := Memory stringLength: s.
    h := Frags + (8 * (((s >> 3) bitXor: (s >> 12)) bitAnd: 4095)).
    f := Memory at: h.
    (f ~= 0 and: [(Memory at: f) = s and: [(Memory at: f + 8) = n and: [(Memory compare: (Memory at: f + 16) with: s count: n) = 0]]]) ifFalse: [
      f ~= 0 ifTrue: [SysRtBase free: f].
      Memory at: h put: 0.
      f := self cut: s n: n.
      (Memory at: f + 48) = 2 ifTrue: [SysRtBase free: f. SErr := 1. ^0].
      Memory at: h put: f].
    (Memory at: f + 48) ifTrue: [^self pend: s n: n].
    (Memory at: f + 24) > 0 ifTrue: [self pend: s n: (Memory at: f + 24)].
    self flush.
    n := Memory at: f + 56.
    [TN + n > TCap] whileTrue: [self grow].
    Memory copyTo: Tb + (8 * TN) from: f + 64 count: 8 * n.
    TN := TN + n.
    (Memory at: f + 40) > 0 ifTrue: [self pend: (Memory at: f + 16) + (Memory at: f + 32) n: (Memory at: f + 40)].
    ^0
  ]
  "nombre écrit par SysRtJit sjn:"
  SysRtAsm class >> num: v [
    <lisp: ''stjit-asm-num''>
    SOn ifFalse: [^0].
    TxtOn ifTrue: [SysRtBase sbInt: Txt n: v].
    (PendN = 0 and: [PI = 0]) ifTrue: [PI := 1. PV := v. ^0].
    PI ifTrue: [PI := 0. self pendInt: PV].
    ^self pendInt: v
  ]
  "début d''une traduction (on : 0 flot coupé, 1 jetons, 2 jetons et texte)"
  SysRtAsm class >> begin: on [
    <lisp: ''stjit-asm-begin''>
    self table.
    SOn := on > 0.
    TxtOn := on = 2.
    TxtOn ifTrue: [
      Txt = 0 ifTrue: [Txt := SysRtBase sbNew].
      Memory at: Txt + 8 put: 0.
      Memory u8At: (Memory at: Txt) put: 0].
    TN := 0.
    PendN := 0.
    PI := 0.
    UN := 0.
    [UK > 0] whileTrue: [UK := UK - 1. SysRtBase free: (Memory at: UList + (8 * UK))].
    UBuf := UBase.
    SErr := 0.
    ^0
  ]
  "point de retour du générateur (boucle structurée abandonnée) : nombre de jetons, et longueur du
   texte gardé au-dessus de 32 bits"
  SysRtAsm class >> mark [
    <lisp: ''stjit-asm-mark''>
    self flush.
    TxtOn ifTrue: [^TN + ((SysRtBase sbLen: Txt) << 32)].
    ^TN
  ]
  SysRtAsm class >> rewind: m [
    <lisp: ''stjit-asm-rewind''>
    TN := m bitAnd: 4294967295.
    TxtOn ifTrue: [
      Memory at: Txt + 8 put: m >> 32.
      Memory u8At: (Memory at: Txt) + (m >> 32) put: 0].
    PendN := 0.
    PI := 0.
    ^0
  ]
  "--- lecture du flot de jetons (Cur : jeton courant)"
  "valeur du nom lu (TokS : sa case, ou 0 et son texte TokP, TokN), ou -1"
  SysRtAsm class >> lookup [
    | s |
    TokS ifTrue: [^Memory at: TokS + 16].
    s := self slotOf: TokP n: TokN.
    (s = 0 or: [(Memory at: s) = 0]) ifTrue: [^-1].
    ^Memory at: s + 16
  ]
  "entrée d une fonction de la table : une fonction redéfinie à chaud depuis sous le même nom (unité
   Lisp) a son ancienne entrée changée en saut vers la nouvelle ; le service appelle la nouvelle,
   l émetteur direct aussi. Un saut vers une fonction d un autre nom (version désoptimisée d un
   dépendant d invariant, nom@deopt ; mise à jour du runtime ; sonde) est un renvoi que le service
   ne connaît pas : l émetteur direct appelle l entrée, comme lui"
  SysRtAsm class >> entry: a [
    | b t f g |
    b := SysRtBase rsbNew.
    SysRtBase sbInt: b n: a.
    SysRtBase sbPutc: b c: 32.
    SysRtBase sbInt: b n: 1.
    (Sys op: 62 p1: (SysRtBase sbStr: b) l1: (SysRtBase sbLen: b) p2: 0 l2: 0) = 1 ifFalse: [^a].
    b := SysRtBase ralloc: 24.
    Sys op: 21 p1: b l1: 24 p2: 0 l2: 0.
    (Memory at: b) = 44 ifFalse: [^a].
    t := Memory at: b + 8.
    (Lisp call: ''dbg-load!'') ifFalse: [^a].
    f := Lisp call: ''dbg-function-at'' with: a.
    g := Lisp call: ''dbg-function-at'' with: t.
    (f = 0 or: [g = 0]) ifTrue: [^a].
    ((Memory at: g + 8) = t and: [(SysRtBase strcmp: (Memory at: f) b: (Memory at: g)) = 0]) ifTrue: [^t].
    ^a
  ]
  "code du nom lu s''il est un mot des formes, sinon 0"
  SysRtAsm class >> wordCode [
    | v |
    v := self lookup.
    (v >= 0 and: [(v bitAnd: 3) = 2]) ifTrue: [^v >> 2].
    ^0
  ]
  "nom suivant consommé (1), sinon 0 sans rien consommer"
  SysRtAsm class >> token [
    | t |
    t := Memory at: Cur.
    t = 0 ifTrue: [^0].
    (t bitAnd: 7) = 0 ifTrue: [TokS := t. Cur := Cur + 8. ^1].
    (t bitAnd: 7) = 5 ifTrue: [TokS := 0. TokN := Memory at: t - 5. TokP := t + 3. Cur := Cur + 8. ^1].
    ^0
  ]
  SysRtAsm class >> open [
    (Memory at: Cur) = 1 ifFalse: [^self fail].
    Cur := Cur + 8.
    ^0
  ]
  SysRtAsm class >> close [
    (Memory at: Cur) = 2 ifFalse: [^self fail].
    Cur := Cur + 8.
    ^0
  ]
  SysRtAsm class >> isClosing [
    | t |
    t := Memory at: Cur.
    ^t = 2 or: [t = 0]
  ]
  SysRtAsm class >> expr [
    | t |
    Err ifTrue: [^0].
    t := Memory at: Cur.
    t = 1 ifTrue: [Cur := Cur + 8. ^self form].
    (t = 2 or: [t = 0]) ifTrue: [^self fail].
    (t bitAnd: 7) = 4 ifTrue: [Cur := Cur + 8. ^self int: t >> 3].
    (t bitAnd: 7) = 6 ifTrue: [Cur := Cur + 8. ^self int: (Memory at: t - 6)].
    self token.
    ^self var
  ]
  "expressions jusqu''à la parenthèse fermante (consommée)"
  SysRtAsm class >> exprs [
    | mark |
    mark := Sp.
    [Err = 0 and: [self isClosing not]] whileTrue: [self stkPush: self expr].
    self close.
    ^self listFrom: mark
  ]
  "liaisons locales : dans la table (valeur case × 4 + 3) ; chaque liaison note dans Binds la case de
   la table et sa valeur d''avant, remise à la sortie de la portée"
  SysRtAsm class >> var [
    | v |
    v := self lookup.
    v < 0 ifTrue: [^self fail].
    (v bitAnd: 3) = 3 ifTrue: [^self node: 9 a: 0 b: v >> 2 c: 0].
    (v bitAnd: 3) = 1 ifTrue: [^self node: 9 a: 1 b: v >> 5 c: 0].
    ^self fail
  ]
  "liaison du nom lu dans la portée qui commence à mark (réutilisée si elle y est déjà)"
  SysRtAsm class >> bind: mark [
    | s i r |
    s := TokS ifTrue: [TokS] ifFalse: [self intern: TokP n: TokN].
    s = 0 ifTrue: [^self fail].
    i := mark.
    [i < BN] whileTrue: [
      (Memory at: Binds + (8 * i)) = s ifTrue: [^(Memory at: s + 16) >> 2].
      i := i + 2].
    BN + 2 > 4096 ifTrue: [^self fail].
    Memory at: Binds + (8 * BN) put: s.
    Memory at: Binds + (8 * BN) + 8 put: (Memory at: s + 16).
    BN := BN + 2.
    r := NLocals.
    NLocals := NLocals + 1.
    Memory at: s + 16 put: r * 4 + 3.
    ^r
  ]
  "liaisons défaites jusqu''à mark, de la dernière à la première"
  SysRtAsm class >> unbindTo: mark [
    [BN > mark] whileTrue: [
      BN := BN - 2.
      Memory at: (Memory at: Binds + (8 * BN)) + 16 put: (Memory at: Binds + (8 * BN) + 8)].
    ^0
  ]
  "--- formes (après la parenthèse ouvrante)"
  SysRtAsm class >> form [
    | v k x c t e |
    self token = 0 ifTrue: [^self fail].
    v := self lookup.
    v < 0 ifTrue: [^self fail].
    (v bitAnd: 3) = 0 ifTrue: [^self set: (self node: 42 xs: self exprs) a: (self entry: v >> 2)].
    (v bitAnd: 3) = 2 ifFalse: [^self fail].
    k := v >> 2.
    (k >= 20 and: [k <= 36]) ifTrue: [^self binForm: k - 20].
    (k >= 40 and: [k <= 42]) ifTrue: [
      x := self expr.
      t := self expr.
      e := self expr.
      self close.
      c := self node: 20 a: k - 40 b: x c: t.
      Memory at: c + 32 put: e.
      ^c].
    k caseOf: {
      [1] -> [^self setForm].
      [11] -> [t := self type. x := self expr. self close. ^self node: 21 a: t b: x c: 0].
      [2] -> [
        c := self expr.
        t := self expr.
        e := self isClosing ifTrue: [0] ifFalse: [self expr].
        self close.
        ^self node: 12 a: c b: t c: e].
      [5] -> [^self node: 14 xs: self exprs].
      [12] -> [t := self type. x := self expr. e := self expr. self close. ^self node: 22 a: t b: x c: e].
      [10] -> [
        x := self isClosing ifTrue: [0] ifFalse: [self expr].
        self close.
        ^self node: 44 a: x b: 0 c: 0].
      [6] -> [^self letForm].
      [7] -> [^self node: 15 xs: self exprs].
      [8] -> [^self node: 16 xs: self exprs].
      [9] -> [x := self expr. self close. ^self node: 17 a: x b: 0 c: 0].
      [3] -> [^self condForm].
      [4] -> [c := self expr. ^self set: (self node: 13 xs: self exprs) a: c].
      [13] -> [self close. ^self node: 30 a: 0 b: 0 c: 0].
      [14] -> [self close. ^self node: 31 a: 0 b: 0 c: 0].
      [15] -> [self close. ^self set: (self node: 41 xs: (self listFrom: Sp)) a: 26]}.
    ^self fail
  ]
  SysRtAsm class >> setForm [
    | i v |
    self token = 0 ifTrue: [^self fail].
    i := self lookup.
    i < 0 ifTrue: [^self fail].
    (i bitAnd: 3) = 3 ifTrue: [v := self expr. self close. ^self node: 11 a: 0 b: i >> 2 c: v].
    (i bitAnd: 3) = 1 ifFalse: [^self fail].
    v := self expr.
    self close.
    ^self node: 11 a: 1 b: i >> 5 c: v
  ]
  "(cond (test corps…) … (else corps…)) : des if imbriqués, comme lc-cond"
  SysRtAsm class >> condForm [
    | mark p r k acc n |
    mark := Sp.
    [Err = 0 and: [self isClosing not]] whileTrue: [
      self open.
      p := Cur.
      r := 0.
      (self token > 0 and: [self wordCode = 17]) ifFalse: [Cur := p. r := self expr].
      self stkPush: r.
      self stkPush: (self node: 14 xs: self exprs)].
    self close.
    Err ifTrue: [^0].
    n := (Sp - mark) >> 1.
    n = 0 ifTrue: [^self fail].
    k := n - 1.
    acc := 0.
    [k >= 0] whileTrue: [
      r := Memory at: Stk + (8 * (mark + (2 * k))).
      p := Memory at: Stk + (8 * (mark + (2 * k) + 1)).
      acc := r ~= 0 ifTrue: [self node: 12 a: r b: p c: acc] ifFalse: [p].
      k := k - 1].
    Sp := mark.
    ^acc
  ]
  "(let ((nom valeur)…) corps…) : valeurs lues dans la portée englobante, puis liées dans l''ordre"
  SysRtAsm class >> letForm [
    | mark mark2 nb i body bmark k |
    mark := Sp.
    self open.
    [Err = 0 and: [self isClosing not]] whileTrue: [
      self open.
      self token = 0 ifTrue: [self fail].
      self stkPush: TokS.
      self stkPush: TokP.
      self stkPush: TokN.
      self stkPush: self expr.
      self close].
    self close.
    Err ifTrue: [^0].
    nb := (Sp - mark) >> 2.
    bmark := BN.
    mark2 := Sp.
    i := 0.
    [i < nb] whileTrue: [
      k := Stk + (8 * (mark + (4 * i))).
      TokS := Memory at: k.
      TokP := Memory at: k + 8.
      TokN := Memory at: k + 16.
      self stkPush: (self node: 11 a: 0 b: (self bind: bmark) c: (Memory at: k + 24)).
      i := i + 1].
    body := self exprs.
    i := 0.
    [i < (self len: body)] whileTrue: [self stkPush: (self at: body i: i). i := i + 1].
    self unbindTo: bmark.
    body := self listFrom: mark2.
    Sp := mark.
    ^self node: 14 xs: body
  ]
  "type facultatif de load et store : u8, sinon un mot (i64)"
  SysRtAsm class >> type [
    | p |
    p := Cur.
    (self token > 0 and: [self wordCode = 18]) ifTrue: [^1].
    Cur := p.
    ^6
  ]
  "(op x…) : de gauche à droite ; sans argument l''élément neutre, (- x) la négation"
  SysRtAsm class >> binForm: op [
    | xs n r j |
    xs := self exprs.
    n := self len: xs.
    n = 0 ifTrue: [
      op = 2 ifTrue: [^self int: 1].
      op = 5 ifTrue: [^self int: -1].
      op = 1 ifTrue: [^self fail].
      ^self int: 0].
    n = 1 ifTrue: [
      op = 1 ifTrue: [^self node: 18 a: (self at: xs i: 0) b: 0 c: 0].
      ^self at: xs i: 0].
    r := self at: xs i: 0.
    j := 1.
    [j < n] whileTrue: [r := self node: 19 a: op b: r c: (self at: xs i: j). j := j + 1].
    ^r
  ]
  "(define (stjit-fN) corps…) suivi du nom : le corps"
  SysRtAsm class >> read [
    self open.
    self token.
    self wordCode = 16 ifFalse: [^self fail].
    self open.
    self token.
    self close.
    Body := self exprs.
    ^Body
  ]
  "--- pliage des constantes (src/lang/lc/30-opt.lisp, lc-fold)"
  "1 et la valeur dans Code, ou 0 (dépassement, division par 0, décalage trop grand : reste une
   erreur à l''exécution) ; / et mod du Lisp : quo: et rem:"
  SysRtAsm class >> eval: op a: a b: b [
    | over |
    over := 0.
    op = 0 ifTrue: [Code := (a + b) ifOverflow: [over := 1. 0]. ^over = 0].
    op = 1 ifTrue: [Code := (a - b) ifOverflow: [over := 1. 0]. ^over = 0].
    op = 2 ifTrue: [Code := (a * b) ifOverflow: [over := 1. 0]. ^over = 0].
    (op = 3 or: [op = 4]) ifTrue: [
      (b = 0 or: [a = self minInt and: [b = -1]]) ifTrue: [^false].
      Code := op = 3 ifTrue: [a quo: b] ifFalse: [a rem: b].
      ^true].
    op = 5 ifTrue: [Code := a bitAnd: b. ^true].
    op = 6 ifTrue: [Code := a bitOr: b. ^true].
    op = 7 ifTrue: [Code := a bitXor: b. ^true].
    (op = 8 or: [op = 9 or: [op = 10]]) ifTrue: [
      (b < 0 or: [b >= 64]) ifTrue: [^false].
      Code := op = 8 ifTrue: [a << b] ifFalse: [op = 9 ifTrue: [a >> b] ifFalse: [a >>> b]].
      ^true].
    Code := ((op = 11 and: [a = b]) or: [(op = 12 and: [a ~= b]) or: [(op = 13 and: [a > b]) or: [(op = 14 and: [a >= b])
      or: [(op = 15 and: [a < b]) or: [op = 16 and: [a <= b]]]]]]) ifTrue: [1] ifFalse: [0].
    ^true
  ]
  SysRtAsm class >> isNeutral: op [ ^op = 0 or: [op = 1 or: [op = 6 or: [op = 7 or: [op = 8 or: [op = 9 or: [op = 10]]]]]] ]
  SysRtAsm class >> foldBin: e [
    | op x y ia |
    op := self ea: e.
    x := self eb: e.
    y := self ec: e.
    ((self isInt: x) and: [self isInt: y]) ifTrue: [
      (self eval: op a: (self ea: x) b: (self ea: y)) ifTrue: [^self int: Code].
      ^0].
    ((self isInt: y v: 0) and: [self isNeutral: op]) ifTrue: [^x].
    ((self isInt: y v: 1) and: [op = 2 or: [op = 3]]) ifTrue: [^x].
    ((self isInt: x v: 0) and: [op = 0 or: [op = 6 or: [op = 7]]]) ifTrue: [^y].
    ((self isInt: x v: 1) and: [op = 2]) ifTrue: [^y].
    ((self isInt: x) and: [op = 0]) ifTrue: [^self node: 19 a: 0 b: y c: (self int: (self ea: x))].
    ((self isInt: y) and: [op = 1]) ifTrue: [
      (self ea: y) = self minInt ifTrue: [^0].
      ^self node: 19 a: 0 b: x c: (self int: 0 - (self ea: y))].
    ((self ek: x) = 19 and: [(self ea: x) = 0 and: [(self isInt: y) and: [op = 0]]]) ifTrue: [
      ia := self ec: x.
      ((self isInt: ia) and: [((self ea: ia) >= 0) = ((self ea: y) >= 0) and: [self eval: 0 a: (self ea: ia) b: (self ea: y)]])
        ifTrue: [^self node: 19 a: 0 b: (self eb: x) c: (self int: Code)].
      ^0].
    ^0
  ]
  SysRtAsm class >> foldStep: e [
    | a |
    a := self ea: e.
    (self ek: e) caseOf: {
      [19] -> [^self foldBin: e].
      [20] -> [
        ((self isInt: (self eb: e)) and: [self isInt: (self ec: e)]) ifTrue: [
          (self eval: a a: (self ea: (self eb: e)) b: (self ea: (self ec: e))) ifTrue: [^self int: Code].
          ^self ed: e].
        ^0].
      [18] -> [((self isInt: a) and: [(self ea: a) ~= self minInt]) ifTrue: [^self int: 0 - (self ea: a)]. ^0].
      [17] -> [(self isInt: a) ifTrue: [^self int: ((self ea: a) = 0 ifTrue: [1] ifFalse: [0])]. ^0].
      [12] -> [
        (self isInt: a v: 0) ifTrue: [(self ec: e) ~= 0 ifTrue: [^self ec: e]. ^self int: 0].
        (self isInt: a) ifTrue: [^self eb: e].
        ^0].
      [13] -> [(self isInt: a v: 0) ifTrue: [^self int: 0]. ^0]}.
    ^0
  ]
  SysRtAsm class >> foldAll: xs [
    | i |
    i := 0.
    [i < (self len: xs)] whileTrue: [Memory at: xs + 8 + (8 * i) put: (self fold: (self at: xs i: i)). i := i + 1].
    ^xs
  ]
  "enfants pliés d''abord (dans l''ordre de lc-nchild), puis le nœud, tant qu''il se replie"
  SysRtAsm class >> fold: e [
    | new |
    (self ek: e) caseOf: {
      [11] -> [Memory at: e + 24 put: (self fold: (self ec: e))].
      [#(17 18)] -> [Memory at: e + 8 put: (self fold: (self ea: e))].
      [44] -> [(self ea: e) ~= 0 ifTrue: [Memory at: e + 8 put: (self fold: (self ea: e))]].
      [21] -> [Memory at: e + 16 put: (self fold: (self eb: e))].
      [12] -> [
        Memory at: e + 8 put: (self fold: (self ea: e)).
        Memory at: e + 16 put: (self fold: (self eb: e)).
        (self ec: e) ~= 0 ifTrue: [Memory at: e + 24 put: (self fold: (self ec: e))]].
      [13] -> [
        Memory at: e + 8 put: (self fold: (self ea: e)).
        self foldAll: (self exs: e)].
      [#(14 15 16 41 42)] -> [self foldAll: (self exs: e)].
      [#(19 22)] -> [
        Memory at: e + 16 put: (self fold: (self eb: e)).
        Memory at: e + 24 put: (self fold: (self ec: e))].
      [20] -> [
        Memory at: e + 16 put: (self fold: (self eb: e)).
        Memory at: e + 24 put: (self fold: (self ec: e)).
        Memory at: e + 32 put: (self fold: (self ed: e))]}.
    new := self foldStep: e.
    new ifTrue: [^self fold: new].
    ^e
  ]
  "--- génération (src/lang/lc/40-codegen.lisp) : code rangé en quatre vecteurs (opcode, a, b,
   à résoudre : 1 = a est une étiquette)"
  SysRtAsm class >> here [ ^N ]
  SysRtAsm class >> emit: op a: a b: b [
    | p q |
    24 * (N + 1) > Cap ifTrue: [
      q := self alloc: 2 * Cap.
      SysRtBase memcpy: q src: Code n: 24 * N.
      Code := q.
      Cap := 2 * Cap].
    p := Code + (24 * N).
    Memory at: p put: op.
    Memory at: p + 8 put: a.
    Memory at: p + 16 put: b.
    N := N + 1.
    ^0
  ]
  SysRtAsm class >> emit: op [ ^self emit: op a: 0 b: 0 ]
  "saut (Jump, JmpIfTrue, JmpIfFalse) : son opérande est une étiquette, résolue à la fin"
  "saut vers une étiquette, noté pour être résolu à la fin"
  SysRtAsm class >> emit: op to: label [
    JN >= 4096 ifTrue: [^self fail].
    Memory at: Jmps + (8 * JN) put: N.
    JN := JN + 1.
    ^self emit: op a: label b: 0
  ]
  SysRtAsm class >> push: v [ ^self emit: 2 a: v b: 0 ]
  SysRtAsm class >> fresh [
    | q |
    LabN = LabCap ifTrue: [
      q := self alloc: 16 * LabCap.
      SysRtBase memcpy: q src: Labels n: 8 * LabN.
      Labels := q.
      LabCap := 2 * LabCap].
    LabN := LabN + 1.
    ^LabN - 1
  ]
  SysRtAsm class >> place: label [ ^Memory at: Labels + (8 * label) put: N ]
  "opcodes par rang : opération binaire, avec dépassement, lecture et écriture par type"
  SysRtAsm class >> binOpcode: op [
    op <= 4 ifTrue: [^22 + op].
    op <= 7 ifTrue: [^26 + op].
    ^27 + op
  ]
  SysRtAsm class >> loadOpcode: ty [ ty = 1 ifTrue: [^53]. ^51 ]
  SysRtAsm class >> storeOpcode: ty [ ty = 1 ifTrue: [^59]. ^52 ]
  SysRtAsm class >> isVoid: e [
    | k |
    k := self ek: e.
    ^k = 22 or: [k = 30 or: [k = 31]]
  ]
  SysRtAsm class >> genVoid: e [
    | k |
    k := self ek: e.
    k = 30 ifTrue: [^self emit: 10].
    k = 31 ifTrue: [^self emit: 11].
    self genExpr: (self eb: e).
    self genExpr: (self ec: e).
    ^self emit: (self storeOpcode: (self ea: e))
  ]
  SysRtAsm class >> genEach: xs [
    | i |
    i := 0.
    [i < (self len: xs)] whileTrue: [self genEffect: (self at: xs i: i). i := i + 1].
    ^0
  ]
  SysRtAsm class >> genAll: xs [
    | i |
    i := 0.
    [i < (self len: xs)] whileTrue: [self genExpr: (self at: xs i: i). i := i + 1].
    ^0
  ]
  SysRtAsm class >> genSeq: xs [
    | i n |
    n := self len: xs.
    n = 0 ifTrue: [^self push: 0].
    i := 0.
    [i < (n - 1)] whileTrue: [self genEffect: (self at: xs i: i). i := i + 1].
    ^self genExpr: (self at: xs i: n - 1)
  ]
  "pour le seul effet : rien ne reste sur la pile"
  SysRtAsm class >> genEffect: e [
    | end els start |
    (self ek: e) caseOf: {
      [2] -> [^0].
      [11] -> [
        (self ea: e) = 0 ifTrue: [self genExpr: (self ec: e). ^self emit: 50 a: (self eb: e) b: 0].
        self push: (self eb: e) * 8.
        self genExpr: (self ec: e).
        ^self emit: 52].
      [12] -> [
        end := self fresh.
        (self ec: e) ~= 0
          ifTrue: [
            els := self fresh.
            self jumpIfFalse: (self ea: e) to: els.
            self genEffect: (self eb: e).
            self emit: 44 to: end.
            self place: els.
            self genEffect: (self ec: e)]
          ifFalse: [
            self jumpIfFalse: (self ea: e) to: end.
            self genEffect: (self eb: e)].
        ^self place: end].
      [14] -> [^self genEach: (self exs: e)].
      [13] -> [
        start := self fresh.
        end := self fresh.
        self place: start.
        self jumpIfFalse: (self ea: e) to: end.
        self genEach: (self exs: e).
        self emit: 44 to: start.
        ^self place: end].
      [#(22 30 31)] -> [^self genVoid: e]}.
    self genExpr: e.
    ^self emit: 3
  ]
  SysRtAsm class >> genExpr: e [
    | els end |
    (self ek: e) caseOf: {
      [2] -> [^self push: (self ea: e)].
      [9] -> [
        (self ea: e) = 0 ifTrue: [^self emit: 49 a: (self eb: e) b: 0].
        self push: (self eb: e) * 8.
        ^self emit: 51].
      [#(11 13)] -> [self genEffect: e. ^self push: 0].
      [12] -> [
        els := self fresh.
        end := self fresh.
        self jumpIfFalse: (self ea: e) to: els.
        self genExpr: (self eb: e).
        self emit: 44 to: end.
        self place: els.
        (self ec: e) ~= 0 ifTrue: [self genExpr: (self ec: e)] ifFalse: [self push: 0].
        ^self place: end].
      [14] -> [^self genSeq: (self exs: e)].
      [15] -> [^self shortCircuit: (self exs: e) and: true].
      [16] -> [^self shortCircuit: (self exs: e) and: false].
      [17] -> [self genExpr: (self ea: e). ^self emit: 34].
      [18] -> [self genExpr: (self ea: e). ^self emit: 27].
      [20] -> [
        "a b op_ovf → résultat drapeau ; drapeau faux : le résultat reste, sinon le repli"
        self genExpr: (self eb: e).
        self genExpr: (self ec: e).
        self emit: 28 + (self ea: e).
        end := self fresh.
        self emit: 46 to: end.
        self emit: 3.
        self genExpr: (self ed: e).
        ^self place: end].
      [19] -> [
        self genExpr: (self eb: e).
        self genExpr: (self ec: e).
        ^self emit: (self binOpcode: (self ea: e))].
      [21] -> [self genExpr: (self eb: e). ^self emit: (self loadOpcode: (self ea: e))].
      [#(22 30 31)] -> [self genVoid: e. ^self push: 0].
      [41] -> [self genAll: (self exs: e). ^self emit: 93].
      [42] -> [self genAll: (self exs: e). ^self emit: 74 a: (self ea: e) b: (self len: (self exs: e))]}.
    "return"
    (self ea: e) ~= 0 ifTrue: [self genExpr: (self ea: e)] ifFalse: [self push: 0].
    ^self emit: 75 a: 1 b: 0
  ]
  "saute à target si c est fausse ; and, or, not et littéraux deviennent des sauts"
  SysRtAsm class >> jumpIfFalse: c to: target [
    | k xs i ok n |
    k := self ek: c.
    (self isInt: c v: 0) ifTrue: [^self emit: 44 to: target].
    k = 2 ifTrue: [^0].
    k = 17 ifTrue: [^self jumpIfTrue: (self ea: c) to: target].
    k = 15 ifTrue: [
      xs := self exs: c.
      i := 0.
      [i < (self len: xs)] whileTrue: [self jumpIfFalse: (self at: xs i: i) to: target. i := i + 1].
      ^0].
    k = 16 ifTrue: [
      xs := self exs: c.
      n := self len: xs.
      n = 0 ifTrue: [^self emit: 44 to: target].
      ok := self fresh.
      i := 0.
      [i < (n - 1)] whileTrue: [self jumpIfTrue: (self at: xs i: i) to: ok. i := i + 1].
      self jumpIfFalse: (self at: xs i: n - 1) to: target.
      ^self place: ok].
    self genExpr: c.
    ^self emit: 46 to: target
  ]
  "saute à target si c est vraie"
  SysRtAsm class >> jumpIfTrue: c to: target [
    | k xs i fail n |
    k := self ek: c.
    (self isInt: c v: 0) ifTrue: [^0].
    k = 2 ifTrue: [^self emit: 44 to: target].
    k = 17 ifTrue: [^self jumpIfFalse: (self ea: c) to: target].
    k = 16 ifTrue: [
      xs := self exs: c.
      i := 0.
      [i < (self len: xs)] whileTrue: [self jumpIfTrue: (self at: xs i: i) to: target. i := i + 1].
      ^0].
    k = 15 ifTrue: [
      xs := self exs: c.
      n := self len: xs.
      n = 0 ifTrue: [^self emit: 44 to: target].
      fail := self fresh.
      i := 0.
      [i < (n - 1)] whileTrue: [self jumpIfFalse: (self at: xs i: i) to: fail. i := i + 1].
      self jumpIfTrue: (self at: xs i: n - 1) to: target.
      ^self place: fail].
    self genExpr: c.
    ^self emit: 45 to: target
  ]
  "and : première valeur nulle, sinon la dernière (1 si vide) ; or : première non nulle, sinon 0"
  SysRtAsm class >> shortCircuit: xs and: isAnd [
    | n end i |
    n := self len: xs.
    n = 0 ifTrue: [^self push: (isAnd ifTrue: [1] ifFalse: [0])].
    end := self fresh.
    i := 0.
    [i < (n - 1)] whileTrue: [
      self genExpr: (self at: xs i: i).
      self emit: 4.
      self emit: (isAnd ifTrue: [46] ifFalse: [45]) to: end.
      self emit: 3.
      i := i + 1].
    self genExpr: (self at: xs i: n - 1).
    ^self place: end
  ]
  "--- traduction : flot lu, plié, assemblé à l''origine donnée ; Code = instructions encodées
   (24 octets chacune), rend leur nombre ou -1 (le texte src n''est pas relu : il sert au service)"
  SysRtAsm class >> assembleAt: origin [
    | i p |
    self table.
    Err := 0.
    SOn ifFalse: [^-1].
    self flush.
    SErr ifTrue: [^-1].
    self emitToken: 0.
    TN := TN - 1.
    Cur := Tb.
    Heap := 0.
    HeapEnd := 0.
    Sp := 0.
    BN := 0.
    NLocals := 0.
    LabN := 0.
    LabCap := 256.
    Labels := self alloc: 8 * LabCap.
    self read.
    self unbindTo: 0.
    Err ifTrue: [^-1].
    self foldAll: Body.
    N := 0.
    JN := 0.
    Cap := 24 * 256.
    Code := self alloc: Cap.
    NLocals > 0 ifTrue: [self emit: 47 a: NLocals b: 0].
    self genSeq: Body.
    self emit: 75 a: 1 b: 0.
    Err ifTrue: [^-1].
    i := 0.
    [i < JN] whileTrue: [
      p := Code + (24 * (Memory at: Jmps + (8 * i))).
      Memory at: p + 8 put: origin + (Memory at: Labels + (8 * (Memory at: p + 8))).
      i := i + 1].
    ^N
  ]
  "texte de la traduction en cours (tampon), quand il est gardé (begin: 2)"
  SysRtAsm class >> text [
    <lisp: ''stjit-asm-text''>
    ^Txt
  ]
  "traduction ajoutée au code de la VM : son entrée, ou -1"
  SysRtAsm class >> unit [
    <lisp: ''stjit-asm-run''>
    | old origin k r |
    old := SysRtBase regionEnter.
    origin := Sys op: 63 p1: 0 l1: 0 p2: 0 l2: 0.
    k := self assembleAt: origin.
    r := -1.
    k > 0 ifTrue: [r := Sys op: 64 p1: Code l1: 24 * k p2: 0 l2: 0].
    SysRtBase regionLeave: old.
    (r >= 0 and: [r ~= origin]) ifTrue: [^-1].
    ^r
  ]
]' ]
  "lecture des métadonnées de débogage du code de la VM (étape 10h-2, src/lang/debug.lisp) : fonctions,
   lignes, sources, globales, structures, désassemblage, piles d''appels ; pour les miroirs du runtime"
  SysRuntime class >> debugSource [ ^'SysModule subclass: SysRtDebug [
  SysRtDebug class >> dbgCallerFp: fp [
    <lisp: ''dbg-caller-fp''>
    ^Memory at: 8 * (fp - 2)
  ]
  SysRtDebug class >> dbgCallerIp: fp [
    <lisp: ''dbg-caller-ip''>
    ^(Memory at: 8 * (fp - 3)) - 1
  ]
  SysRtDebug class >> dbgCallerLimit: fp [
    <lisp: ''dbg-caller-limit''>
    ^(fp - 3) - (self dbgFrameNargs: fp)
  ]
  SysRtDebug class >> dbgCodeA: i [
    <lisp: ''dbg-code-a''>
    ^Memory at: (Lisp at: ''dbg-code'') + (((3 * i) + 1) * 8)
  ]
  SysRtDebug class >> dbgCodeOp: i [
    <lisp: ''dbg-code-op''>
    ^Memory at: (Lisp at: ''dbg-code'') + ((3 * i) * 8)
  ]
  SysRtDebug class >> dbgCodeSize [
    <lisp: ''dbg-code-size''>
    ^Sys op: self dbgOpCodeSize p1: 0 l1: 0 p2: 0 l2: 0
  ]
  SysRtDebug class >> dbgDescribeInto: b p: p sname: sname [
    <lisp: ''dbg-describe-into!''>
    | s i fl |
    s := self dbgStructNamed: sname.
    i := 0.
    fl := 0.
    SysRtBase sbPuts: b s: sname.
    s ifTrue: [SysRtBase sbPutc: b c: 123. [i < (Memory at: (Memory at: s + 40) + 8)] whileTrue: [fl := SysRtBase vecGet: (Memory at: s + 40) i: i. i > 0 ifTrue: [SysRtBase sbPutc: b c: 32]. SysRtBase sbPuts: b s: (Memory at: fl + 0). SysRtBase sbPutc: b c: 61. (Memory at: fl + 16) = 7 ifTrue: [self dbgDescribeInto: b p: p + (Memory at: fl + 8) sname: (Memory at: fl + 24)] ifFalse: [self dbgSbInt: b n: (self dbgFieldValue: p + (Memory at: fl + 8) kind: (Memory at: fl + 16))]. i := i + 1]. SysRtBase sbPutc: b c: 125] ifFalse: [SysRtBase sbPuts: b s: ''?''].
    ^b
  ]
  SysRtDebug class >> dbgDisasmInto: b f: f [
    <lisp: ''dbg-disasm-into!''>
    ^self dbgDisasmRangeInto: b start: (Memory at: f + 8) end: (Memory at: f + 16)
  ]
  SysRtDebug class >> dbgFunctionAt: ip [
    <lisp: ''dbg-function-at''>
    | lo hi f mid |
    (self dbgLoad) ifTrue: [lo := 0. hi := Memory at: (Lisp at: ''dbg-fns'') + 8. f := 0. [lo < hi] whileTrue: [mid := (lo + hi) >> 1. (Memory at: (SysRtBase vecGet: (Lisp at: ''dbg-fns'') i: mid) + 8) <= ip ifTrue: [lo := mid + 1] ifFalse: [hi := mid]]. lo > 0 ifTrue: [f := SysRtBase vecGet: (Lisp at: ''dbg-fns'') i: lo - 1. ip < (Memory at: f + 16) ifTrue: [^f]. ^0]. ^0].
    ^0
  ]
  SysRtDebug class >> dbgFunction: i [
    <lisp: ''dbg-function''>
    ^SysRtBase vecGet: (Lisp at: ''dbg-fns'') i: i
  ]
  SysRtDebug class >> dbgGlobalValue: g [
    <lisp: ''dbg-global-value''>
    ^Memory at: (Memory at: g + 8)
  ]
  SysRtDebug class >> dbgLineAt: ip [
    <lisp: ''dbg-line-at''>
    | e |
    e := self dbgLineEntry: ip.
    e < 0 ifTrue: [^0].
    ^SysRtBase vecGet: (Lisp at: ''dbg-lines'') i: (3 * e) + 2
  ]
  SysRtDebug class >> dbgLocalValue: fp k: k [
    <lisp: ''dbg-local-value''>
    ^Memory at: 8 * (fp + k)
  ]
  SysRtDebug class >> dbgParamValue: f fp: fp i: i [
    <lisp: ''dbg-param-value''>
    ^Memory at: 8 * (((fp - 3) - (Memory at: (Memory at: f + 24) + 8)) + i)
  ]
  SysRtDebug class >> dbgReadCode: start n: n [
    <lisp: ''dbg-read-code!''>
    | got |
    got := 0.
    (Lisp at: ''dbg-arg'') = 0 ifTrue: [Lisp at: ''dbg-arg'' put: (SysRtBase sbNew)].
    Memory at: (Lisp at: ''dbg-arg'') + 8 put: 0.
    self dbgSbInt: (Lisp at: ''dbg-arg'') n: start.
    SysRtBase sbPutc: (Lisp at: ''dbg-arg'') c: 32.
    self dbgSbInt: (Lisp at: ''dbg-arg'') n: n.
    got := Sys op: self dbgOpCodeRead p1: (SysRtBase sbStr: (Lisp at: ''dbg-arg'')) l1: (SysRtBase sbLen: (Lisp at: ''dbg-arg'')) p2: 0 l2: 0.
    (24 * got) > (Lisp at: ''dbg-code-cap'') ifTrue: [Lisp at: ''dbg-code-cap'' put: 24 * got. Lisp at: ''dbg-code'' put: (SysRtBase xmalloc: (Lisp at: ''dbg-code-cap''))].
    Sys op: self dbgOpFetch p1: (Lisp at: ''dbg-code'') l1: 24 * got p2: 0 l2: 0.
    ^got
  ]
  SysRtDebug class >> dbgSbInt: b n: n [
    <lisp: ''dbg-sb-int!''>
    n < 0 ifTrue: [SysRtBase sbPutc: b c: 45. self dbgSbNeg: b n: n] ifFalse: [self dbgSbNeg: b n: n negated].
    ^b
  ]
  SysRtDebug class >> dbgSourceAt: ip [
    <lisp: ''dbg-source-at''>
    | e |
    e := self dbgLineEntry: ip.
    e < 0 ifTrue: [^0].
    ^Memory at: (SysRtBase vecGet: (Lisp at: ''dbg-files'') i: (SysRtBase vecGet: (Lisp at: ''dbg-lines'') i: (3 * e) + 1)) + 0
  ]
  SysRtDebug class >> dbgSourceInto: b f: f [
    <lisp: ''dbg-source-into!''>
    | file p end line stop |
    file := SysRtBase vecGet: (Lisp at: ''dbg-files'') i: (Memory at: f + 40).
    p := 0.
    end := 0.
    line := 1.
    stop := 0.
    p := Memory at: file + 8.
    end := p + (Memory at: file + 16).
    [p < end and: [line < (Memory at: f + 48)]] whileTrue: [(Memory u8At: p) = 10 ifTrue: [line := line + 1]. p := p + 1].
    stop := p.
    [stop < end and: [line <= (Memory at: f + 56)]] whileTrue: [(Memory u8At: stop) = 10 ifTrue: [line := line + 1]. stop := stop + 1].
    (stop > p and: [(Memory u8At: stop - 1) = 10]) ifTrue: [stop := stop - 1].
    (Memory at: f + 48) > 0 ifTrue: [SysRtBase sbPutn: b p: p k: stop - p].
    ^b
  ]
  SysRtDebug class >> dbgStructNamed: s [
    <lisp: ''dbg-struct-named''>
    | i n r |
    i := 0.
    n := (self dbgLoad) ifTrue: [Memory at: (Lisp at: ''dbg-structs'') + 8] ifFalse: [0].
    r := 0.
    [r = 0 and: [i < n]] whileTrue: [(SysRtBase strcmp: (Memory at: (SysRtBase vecGet: (Lisp at: ''dbg-structs'') i: i) + 0) b: s) = 0 ifTrue: [r := SysRtBase vecGet: (Lisp at: ''dbg-structs'') i: i]. i := i + 1].
    ^r
  ]
  SysRtDebug class >> dbgFrameNargs: fp [
    <lisp: ''dbg-frame-nargs''>
    ^Memory at: 8 * (fp - 1)
  ]
  SysRtDebug class >> dbgFieldValue: p kind: kind [
    <lisp: ''dbg-field-value''>
    kind = 0 ifTrue: [^Memory i8At: p].
    kind = 1 ifTrue: [^Memory u8At: p].
    kind = 2 ifTrue: [^Memory i16At: p].
    kind = 3 ifTrue: [^Memory u16At: p].
    kind = 4 ifTrue: [^Memory i32At: p].
    kind = 5 ifTrue: [^Memory u32At: p].
    ^Memory at: p
  ]
  SysRtDebug class >> dbgDisasmRangeInto: b start: start end: end [
    <lisp: ''dbg-disasm-range-into!''>
    | n targets i ip op f |
    n := self dbgReadCode: start n: end - start.
    targets := SysRtBase hashNew: 0.
    i := 0.
    ip := 0.
    op := 0.
    f := 0.
    [i < n] whileTrue: [op := self dbgCodeOp: i. (self dbgOperandKind: op) = 3 ifTrue: [SysRtBase hashPut: targets k: (self dbgCodeA: i) + 1 v: 1]. i := i + 1].
    i := 0.
    [i < n] whileTrue: [ip := start + i. f := self dbgFunctionAt: ip. (f and: [(Memory at: f + 8) = ip]) ifTrue: [SysRtBase sbPuts: b s: (Memory at: f + 0). SysRtBase sbPuts: b s: '':
''] ifFalse: [(SysRtBase hashHas: targets k: ip + 1) ifTrue: [SysRtBase sbPutc: b c: 76. self dbgSbPad4: b n: ip. SysRtBase sbPuts: b s: '':
'']]. SysRtBase sbPuts: b s: ''  ''. self dbgSbPad4: b n: ip. SysRtBase sbPuts: b s: ''  ''. self dbgInstrInto: b op: (self dbgCodeOp: i) x: (self dbgCodeA: i) y: (self dbgCodeB: i) symbolic: 1. SysRtBase sbPutc: b c: 10. i := i + 1].
    ^b
  ]
  SysRtDebug class >> dbgLoad [
    <lisp: ''dbg-load!''>
    | n |
    (Lisp at: ''dbg-ready'') = 0 ifTrue: [n := Sys op: self dbgOpInfo p1: 0 l1: 0 p2: 0 l2: 0. n < 0 ifTrue: [Lisp at: ''dbg-ready'' put: -1] ifFalse: [Lisp at: ''dbg-buf'' put: (SysRtBase xmalloc: n). Sys op: self dbgOpFetch p1: (Lisp at: ''dbg-buf'') l1: n p2: 0 l2: 0. Lisp at: ''dbg-pos'' put: 6. Lisp at: ''dbg-files'' put: (SysRtBase vecNew). Lisp at: ''dbg-fns'' put: (SysRtBase vecNew). Lisp at: ''dbg-lines'' put: (SysRtBase vecNew). Lisp at: ''dbg-globals'' put: (SysRtBase vecNew). Lisp at: ''dbg-structs'' put: (SysRtBase vecNew). self dbgReadFiles. self dbgReadFunctions. self dbgReadLines. self dbgReadGlobals. self dbgReadStructs. Lisp at: ''dbg-ready'' put: 1]].
    ^(Lisp at: ''dbg-ready'') = 1
  ]
  SysRtDebug class >> dbgLineEntry: ip [
    <lisp: ''dbg-line-entry''>
    | f lo hi i mid |
    f := self dbgFunctionAt: ip.
    lo := 0.
    hi := 0.
    i := -1.
    f ifTrue: [hi := (Memory at: (Lisp at: ''dbg-lines'') + 8) quo: 3. [lo < hi] whileTrue: [mid := (lo + hi) >> 1. (SysRtBase vecGet: (Lisp at: ''dbg-lines'') i: 3 * mid) <= ip ifTrue: [lo := mid + 1] ifFalse: [hi := mid]]. (lo > 0 and: [(SysRtBase vecGet: (Lisp at: ''dbg-lines'') i: 3 * (lo - 1)) >= (Memory at: f + 8)]) ifTrue: [i := lo - 1]].
    ^i
  ]
  SysRtDebug class >> dbgSbNeg: b n: n [
    <lisp: ''dbg-sb-neg!''>
    n <= -10 ifTrue: [self dbgSbNeg: b n: (n quo: 10)].
    ^SysRtBase sbPutc: b c: 48 - (n rem: 10)
  ]
  SysRtDebug class >> dbgOperandKind: op [
    <lisp: ''dbg-operand-kind''>
    ^(Memory u8At: (Lisp at: ''dbg-operand-kinds'') + op) - 48
  ]
  SysRtDebug class >> dbgSbPad4: b n: n [
    <lisp: ''dbg-sb-pad4!''>
    n < 1000 ifTrue: [SysRtBase sbPutc: b c: 48].
    n < 100 ifTrue: [SysRtBase sbPutc: b c: 48].
    n < 10 ifTrue: [SysRtBase sbPutc: b c: 48].
    ^self dbgSbInt: b n: n
  ]
  SysRtDebug class >> dbgInstrInto: b op: op x: x y: y symbolic: symbolic [
    <lisp: ''dbg-instr-into!''>
    | k |
    k := self dbgOperandKind: op.
    SysRtBase sbPuts: b s: (self dbgMnemonic: op).
    k = 1 ifTrue: [SysRtBase sbPutc: b c: 32. self dbgSbInt: b n: x] ifFalse: [k = 2 ifTrue: [SysRtBase sbPutc: b c: 32. self dbgSbInt: b n: x] ifFalse: [k = 3 ifTrue: [SysRtBase sbPutc: b c: 32. symbolic ifTrue: [self dbgTargetInto: b a: x] ifFalse: [self dbgSbInt: b n: x]] ifFalse: [k = 4 ifTrue: [SysRtBase sbPutc: b c: 32. symbolic ifTrue: [self dbgTargetInto: b a: x] ifFalse: [self dbgSbInt: b n: x]. SysRtBase sbPutc: b c: 32. self dbgSbInt: b n: y]]]].
    ^b
  ]
  SysRtDebug class >> dbgCodeB: i [
    <lisp: ''dbg-code-b''>
    ^Memory at: (Lisp at: ''dbg-code'') + (((3 * i) + 2) * 8)
  ]
  SysRtDebug class >> dbgReadFiles [
    <lisp: ''dbg-read-files!''>
    | n f len |
    n := self dbgUint.
    [n > 0] whileTrue: [f := SysRtBase xmalloc: 24. len := 0. Memory at: f + 0 put: (self dbgStr). len := self dbgUint. Memory at: f + 8 put: (Lisp at: ''dbg-buf'') + (Lisp at: ''dbg-pos''). Memory at: f + 16 put: len. Lisp at: ''dbg-pos'' put: (Lisp at: ''dbg-pos'') + len. SysRtBase vecPush: (Lisp at: ''dbg-files'') x: f. n := n - 1]
  ]
  SysRtDebug class >> dbgReadFunctions [
    <lisp: ''dbg-read-functions!''>
    | n f |
    n := self dbgUint.
    [n > 0] whileTrue: [f := SysRtBase xmalloc: 80. Memory at: f + 0 put: (self dbgStr). Memory at: f + 8 put: (self dbgUint). Memory at: f + 16 put: (self dbgUint). Memory at: f + 24 put: (self dbgStrs). Memory at: f + 32 put: (self dbgStrs). Memory at: f + 40 put: (self dbgUint). Memory at: f + 48 put: (self dbgUint). Memory at: f + 56 put: (self dbgUint). Memory at: f + 64 put: (self dbgUints). Memory at: f + 72 put: (self dbgUints). SysRtBase vecPush: (Lisp at: ''dbg-fns'') x: f. n := n - 1]
  ]
  SysRtDebug class >> dbgReadLines [
    <lisp: ''dbg-read-lines!''>
    | n |
    n := self dbgUint.
    [n > 0] whileTrue: [SysRtBase vecPush: (Lisp at: ''dbg-lines'') x: (self dbgUint). SysRtBase vecPush: (Lisp at: ''dbg-lines'') x: (self dbgUint). SysRtBase vecPush: (Lisp at: ''dbg-lines'') x: (self dbgUint). n := n - 1]
  ]
  SysRtDebug class >> dbgReadGlobals [
    <lisp: ''dbg-read-globals!''>
    | n g |
    n := self dbgUint.
    [n > 0] whileTrue: [g := SysRtBase xmalloc: 24. Memory at: g + 0 put: (self dbgStr). Memory at: g + 8 put: (self dbgUint). Memory at: g + 16 put: (self dbgUint). SysRtBase vecPush: (Lisp at: ''dbg-globals'') x: g. n := n - 1]
  ]
  SysRtDebug class >> dbgReadStructs [
    <lisp: ''dbg-read-structs!''>
    | n s nf fields fl |
    n := self dbgUint.
    [n > 0] whileTrue: [s := SysRtBase xmalloc: 48. nf := 0. fields := SysRtBase vecNew. Memory at: s + 0 put: (self dbgStr). Memory at: s + 8 put: (self dbgUint). Memory at: s + 16 put: (self dbgUint). Memory at: s + 24 put: (self dbgUint). Memory at: s + 32 put: (self dbgUint). nf := self dbgUint. [nf > 0] whileTrue: [fl := SysRtBase xmalloc: 32. Memory at: fl + 0 put: (self dbgStr). Memory at: fl + 8 put: (self dbgUint). Memory at: fl + 16 put: (self dbgUint). Memory at: fl + 24 put: ((Memory at: fl + 16) = 7 ifTrue: [self dbgStr] ifFalse: [0]). SysRtBase vecPush: fields x: fl. nf := nf - 1]. Memory at: s + 40 put: fields. SysRtBase vecPush: (Lisp at: ''dbg-structs'') x: s. n := n - 1]
  ]
  SysRtDebug class >> dbgMnemonic: op [
    <lisp: ''dbg-mnemonic''>
    | s i start |
    (Lisp at: ''dbg-mnemonics'') = 0 ifTrue: [s := SysRtBase strdup: (Lisp at: ''dbg-mnemonics-text''). i := 0. start := 0. Lisp at: ''dbg-mnemonics'' put: (SysRtBase vecNew). [Memory u8At: s + i] whileTrue: [(Memory u8At: s + i) = 32 ifTrue: [Memory u8At: s + i put: 0. SysRtBase vecPush: (Lisp at: ''dbg-mnemonics'') x: s + start. start := i + 1]. i := i + 1]. SysRtBase vecPush: (Lisp at: ''dbg-mnemonics'') x: s + start].
    ^SysRtBase vecGet: (Lisp at: ''dbg-mnemonics'') i: op
  ]
  SysRtDebug class >> dbgTargetInto: b a: a [
    <lisp: ''dbg-target-into!''>
    | f |
    f := self dbgFunctionAt: a.
    (f and: [(Memory at: f + 8) = a]) ifTrue: [SysRtBase sbPuts: b s: (Memory at: f + 0)] ifFalse: [SysRtBase sbPutc: b c: 76. self dbgSbPad4: b n: a].
    ^b
  ]
  SysRtDebug class >> dbgUint [
    <lisp: ''dbg-uint''>
    | v shift b |
    v := 0.
    shift := 0.
    b := 128.
    [b >= 128] whileTrue: [b := self dbgByte. v := v bitOr: ((b bitAnd: 127) << shift). shift := shift + 7].
    ^v
  ]
  SysRtDebug class >> dbgStr [
    <lisp: ''dbg-str''>
    | n p |
    n := self dbgUint.
    p := 0.
    p := SysRtBase xmalloc: n + 1.
    Memory copyTo: p from: (Lisp at: ''dbg-buf'') + (Lisp at: ''dbg-pos'') count: n.
    Memory u8At: p + n put: 0.
    Lisp at: ''dbg-pos'' put: (Lisp at: ''dbg-pos'') + n.
    ^p
  ]
  SysRtDebug class >> dbgStrs [
    <lisp: ''dbg-strs''>
    | n v |
    n := self dbgUint.
    v := SysRtBase vecNew.
    [n > 0] whileTrue: [SysRtBase vecPush: v x: (self dbgStr). n := n - 1].
    ^v
  ]
  SysRtDebug class >> dbgUints [
    <lisp: ''dbg-uints''>
    | n v |
    n := self dbgUint.
    v := SysRtBase vecNew.
    [n > 0] whileTrue: [SysRtBase vecPush: v x: (self dbgUint). n := n - 1].
    ^v
  ]
  SysRtDebug class >> dbgByte [
    <lisp: ''dbg-byte''>
    | b |
    b := Memory u8At: (Lisp at: ''dbg-buf'') + (Lisp at: ''dbg-pos'').
    Lisp at: ''dbg-pos'' put: (Lisp at: ''dbg-pos'') + 1.
    ^b
  ]
  SysRtDebug class >> methPrim: m [
    <inline>
    <arg: #m type: ''Oop''>
    ^self intVal: (self oopAt: m i: 7)
  ]
  SysRtDebug class >> isFrozen: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(self isPtr: o) and: [(Memory at: o + 16) bitAnd: 8]
  ]
  SysRtDebug class >> methCode: m [
    <inline>
    <arg: #m type: ''Oop''>
    <returns: ''Oop''>
    ^self oopAt: m i: 4
  ]
  SysRtDebug class >> methOwner: m [
    <inline>
    <arg: #m type: ''Oop''>
    <returns: ''Oop''>
    ^self oopAt: m i: 6
  ]
  SysRtDebug class >> argSlot: argc i: i [
    <inline>
    ^(Lisp at: ''ip-sp'') - ((argc - i) + 1)
  ]
  SysRtDebug class >> push: v [
    <arg: #v type: ''Oop''>
    self ctxAtPut: (Lisp at: ''ip-ctx'') i: (Lisp at: ''ip-sp'') v: v.
    Lisp at: ''ip-sp'' put: (Lisp at: ''ip-sp'') + 1
  ]
  SysRtDebug class >> barrier: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^((Memory at: o + 16) bitAnd: 72) ifTrue: [Lisp call: ''barrier-hit!'' with: o] ifFalse: [0]
  ]
  SysRtDebug class >> oopSize: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(Memory at: o + 16) >> 8
  ]
  SysRtDebug class >> methNargs: m [
    <inline>
    <arg: #m type: ''Oop''>
    ^self intVal: (self oopAt: m i: 0)
  ]
  SysRtDebug class >> methNtemps: m [
    <inline>
    <arg: #m type: ''Oop''>
    ^self intVal: (self oopAt: m i: 1)
  ]
  SysRtDebug class >> isYoung: v [
    <inline>
    <arg: #v type: ''Oop''>
    ^(v >= (Lisp at: ''nur-lo'')) and: [(v < (Lisp at: ''nur-hi'')) and: [self isPtr: v]]
  ]
  SysRtDebug class >> oopClass: o [
    <inline>
    <arg: #o type: ''Oop''>
    <returns: ''Oop''>
    ^(o bitAnd: 3) = 0 ifTrue: [(Memory at: o) as: ''Oop''] ifFalse: [(o bitAnd: 1) = 1 ifTrue: [Lisp at: ''cls-smallint''] ifFalse: [Lisp at: ''cls-smallfloat'']]
  ]
  SysRtDebug class >> oopByteAtPut: o i: i v: v [
    <inline>
    <arg: #o type: ''Oop''>
    ^Memory u8At: (o + 24) + i put: v
  ]
  SysRtDebug class >> methStack: m [
    <inline>
    <arg: #m type: ''Oop''>
    ^self intVal: (self oopAt: m i: 2)
  ]
  SysRtDebug class >> isFitsInt: r [
    <inline>
    ^((r << 1) >> 1) = r
  ]
  SysRtDebug class >> isImm: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^o bitAnd: 3
  ]
  SysRtDebug class >> oopFmt: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(Memory at: o + 16) bitAnd: 3
  ]
  SysRtDebug class >> oopAt: o i: i [
    <inline>
    <arg: #o type: ''Oop''>
    <returns: ''Oop''>
    ^(Memory at: o + ((i + 3) * 8)) as: ''Oop''
  ]
  SysRtDebug class >> methLits: m [
    <inline>
    <arg: #m type: ''Oop''>
    <returns: ''Oop''>
    ^self oopAt: m i: 3
  ]
  SysRtDebug class >> oopAtPut: o i: i v: v [
    <inline>
    <barrier>
    <arg: #o type: ''Oop''>
    <arg: #v type: ''Oop''>
    | p |
    p := o + (24 + (8 * i)).
    Memory at: p put: v.
    ^Lisp call: ''wb-at!'' with: o with: p with: v
  ]
  SysRtDebug class >> fwd: v [
    <inline>
    <arg: #v type: ''Oop''>
    <returns: ''Oop''>
    ^(Lisp at: ''fwd-live'') ifTrue: [(Lisp call: ''fwd-chase'' with: v) as: ''Oop''] ifFalse: [v]
  ]
  SysRtDebug class >> stBool: b [
    <inline>
    <returns: ''Oop''>
    ^b ifTrue: [Lisp at: ''st-true''] ifFalse: [Lisp at: ''st-false'']
  ]
  SysRtDebug class >> isPtr: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(o bitAnd: 3) not
  ]
  SysRtDebug class >> isInt: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^o bitAnd: 1
  ]
  SysRtDebug class >> oopByteAt: o i: i [
    <inline>
    <arg: #o type: ''Oop''>
    ^Memory u8At: (o + 24) + i
  ]
  SysRtDebug class >> ctxAtPut: o i: i v: v [
    <inline>
    <barrier>
    <arg: #o type: ''Oop''>
    <arg: #v type: ''Oop''>
    ^Memory at: o + ((i + 3) * 8) put: v
  ]
  SysRtDebug class >> methSel: m [
    <inline>
    <arg: #m type: ''Oop''>
    <returns: ''Oop''>
    ^self oopAt: m i: 5
  ]
  SysRtDebug class >> max: a b: b [
    <inline>
    ^a > b ifTrue: [a] ifFalse: [b]
  ]
  SysRtDebug class >> isFwdReplaced: v [
    <inline>
    <arg: #v type: ''Oop''>
    ^(self isPtr: v) and: [(Memory at: v + 16) bitAnd: 32]
  ]
  SysRtDebug class >> intVal: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^o >> 1
  ]
  SysRtDebug class >> arg: argc i: i [
    <inline>
    <returns: ''Oop''>
    ^self oopAt: (Lisp at: ''ip-ctx'') i: (self argSlot: argc i: i)
  ]
  SysRtDebug class >> min: a b: b [
    <inline>
    ^a < b ifTrue: [a] ifFalse: [b]
  ]
  SysRtDebug class >> isFloat: o [
    <inline>
    <arg: #o type: ''Oop''>
    ^(o bitAnd: 7) = 2
  ]
  SysRtDebug class >> stInt: n [
    <inline>
    <returns: ''Oop''>
    ^((n << 1) bitOr: 1) as: ''Oop''
  ]
  SysRtDebug class >> primReturn: argc v: v [
    <inline>
    <arg: #v type: ''Oop''>
    Lisp at: ''ip-sp'' put: (Lisp at: ''ip-sp'') - (argc + 1).
    self push: v.
    ^1
  ]
  SysRtDebug class >> dbgOpCodeSize [ <constant> ^63 ]
  SysRtDebug class >> dbgOpCodeRead [ <constant> ^62 ]
  SysRtDebug class >> dbgOpInfo [ <constant> ^61 ]
  SysRtDebug class >> dbgOpFetch [ <constant> ^21 ]
]' ]
  SysRuntime class >> cliSource [ ^'SysModule subclass: SysRtCli [
  "démarrage de la CLI et boucle interactive (90-boot.lisp, 85-repl.lisp), installation des unités du
   Smalltalk système (56-lispmirror.lisp) : objet fermé, étape 10h-5 ; plus d''appel au compilateur
   Smalltalk écrit en Lisp (st-eval-lisp!) depuis l''étape 10i-1"
  SysRtCli class >> lmSbWord: b w: w [
    <lisp: ''lm-sb-word!''>
    | i |
    i := 0.
    [i < 8] whileTrue: [Lisp call: ''sb-putc!'' with: b with: ((w >>> (8 * i)) bitAnd: 255). i := i + 1]
  ]
  SysRtCli class >> lmSysEnv: x [
    <lisp: ''lm-sys-env''>
    <returns: ''Oop''>
    | nf ng v i f g r a |
    nf := Lisp call: ''oop-size'' with: (Lisp call: ''oop-at'' with: x with: 0).
    ng := Lisp call: ''oop-size'' with: (Lisp call: ''oop-at'' with: x with: 1).
    v := Lisp call: ''vec-new''.
    i := 0.
    f := 0.
    g := 0.
    r := 0.
    a := 0.
    [i < nf] whileTrue: [f := Lisp call: ''lm-index-named'' with: (Lisp call: ''oop-cstr'' with: (Lisp call: ''oop-at'' with: (Lisp call: ''oop-at'' with: x with: 0) with: i)). Lisp call: ''vec-push!'' with: v with: (f < 0 ifTrue: [-1] ifFalse: [Memory at: (Lisp call: ''dbg-function'' with: f) + 8]). Lisp call: ''vec-push!'' with: v with: (f < 0 ifTrue: [-1] ifFalse: [Memory at: (Memory at: (Lisp call: ''dbg-function'' with: f) + 24) + 8]). i := i + 1].
    i := 0.
    [i < ng] whileTrue: [g := Lisp call: ''lm-global-index'' with: (Lisp call: ''oop-cstr'' with: (Lisp call: ''oop-at'' with: (Lisp call: ''oop-at'' with: x with: 1) with: i)). Lisp call: ''vec-push!'' with: v with: (g < 0 ifTrue: [-1] ifFalse: [Memory at: (Lisp call: ''vec-get'' with: (Lisp at: ''dbg-globals'') with: g) + 8]). Lisp call: ''vec-push!'' with: v with: (g < 0 ifTrue: [0] ifFalse: [(Memory at: (Lisp call: ''vec-get'' with: (Lisp at: ''dbg-globals'') with: g) + 16) bitAnd: 2]). i := i + 1].
    Lisp call: ''gc-ensure!'' with: (256 + (8 * (Memory at: v + 8))) + ((4 * 32) * (nf + ng)).
    r := Lisp call: ''array-new'' with: 11.
    Lisp call: ''oop-at-put!'' with: r with: 0 with: (Lisp call: ''st-int'' with: (Lisp call: ''dbg-code-size'')).
    Lisp call: ''oop-at-put!'' with: r with: 10 with: (Lisp call: ''st-int'' with: (Memory spareBase)).
    Lisp call: ''oop-at-put!'' with: r with: 1 with: (Lisp call: ''st-int'' with: (Lisp call: ''max'' with: ((Memory spareBase) quo: 8) with: (Memory at: (Lisp at: ''dbg-globals'') + 8))).
    Lisp call: ''oop-at-put!'' with: r with: 2 with: (Lisp call: ''st-int'' with: ((Memory spareEnd) quo: 8)).
    Lisp call: ''oop-at-put!'' with: r with: 3 with: (Lisp call: ''st-int'' with: (Memory at: (Lisp at: ''dbg-files'') + 8)).
    Lisp call: ''oop-at-put!'' with: r with: 4 with: (Lisp call: ''st-int'' with: (Memory heapBase)).
    Lisp call: ''oop-at-put!'' with: r with: 5 with: (Lisp call: ''st-int'' with: (Memory heapEnd)).
    i := 0.
    [i < 4] whileTrue: [Lisp call: ''oop-at-put!'' with: r with: 6 + i with: (Lisp call: ''array-new'' with: (i < 2 ifTrue: [nf] ifFalse: [ng])). i := i + 1].
    i := 0.
    [i < nf] whileTrue: [Lisp call: ''oop-at-put!'' with: (Lisp call: ''oop-at'' with: r with: 6) with: i with: (Lisp call: ''st-int'' with: (Lisp call: ''vec-get'' with: v with: 2 * i)). Lisp call: ''oop-at-put!'' with: (Lisp call: ''oop-at'' with: r with: 7) with: i with: (Lisp call: ''st-int'' with: (Lisp call: ''vec-get'' with: v with: (2 * i) + 1)). i := i + 1].
    i := 0.
    [i < ng] whileTrue: [a := (2 * nf) + (2 * i). Lisp call: ''oop-at-put!'' with: (Lisp call: ''oop-at'' with: r with: 8) with: i with: (Lisp call: ''st-int'' with: (Lisp call: ''vec-get'' with: v with: a)). Lisp call: ''oop-at-put!'' with: (Lisp call: ''oop-at'' with: r with: 9) with: i with: (Lisp call: ''st-int'' with: (Lisp call: ''vec-get'' with: v with: a + 1)). i := i + 1].
    Lisp call: ''free'' with: (Memory at: v + 0).
    Lisp call: ''free'' with: v.
    ^r
  ]
  SysRtCli class >> lmSysInstall: x [
    <lisp: ''lm-sys-install''>
    <returns: ''Oop''>
    | code n origin cell cells init strs i k s p r pa pb w blob v fn |
    code := Lisp call: ''oop-at'' with: x with: 0.
    n := (Lisp call: ''oop-size'' with: (Lisp call: ''oop-at'' with: x with: 0)) quo: 24.
    origin := Lisp call: ''int-val'' with: (Lisp call: ''oop-at'' with: x with: 5).
    cell := Lisp call: ''int-val'' with: (Lisp call: ''oop-at'' with: x with: 6).
    cells := Lisp call: ''int-val'' with: (Lisp call: ''oop-at'' with: x with: 7).
    init := Lisp call: ''int-val'' with: (Lisp call: ''oop-at'' with: x with: 8).
    strs := Lisp call: ''oop-at'' with: x with: 3.
    i := 0.
    k := 0.
    s := 0.
    p := 0.
    r := 0.
    pa := Lisp call: ''sb-new''.
    pb := Lisp call: ''sb-new''.
    w := Lisp call: ''sb-new''.
    blob := 0.
    v := 0.
    (Lisp call: ''dbg-code-size'') ~= origin ifTrue: [^Lisp call: ''lm-sys-error'' with: ''code changed since the unit was compiled''].
    (Lisp call: ''max'' with: ((Memory spareBase) quo: 8) with: (Memory at: (Lisp at: ''dbg-globals'') + 8)) ~= cell ifTrue: [^Lisp call: ''lm-sys-error'' with: ''globals changed since the unit was compiled''].
    (cell + cells) > ((Memory spareEnd) quo: 8) ifTrue: [^Lisp call: ''lm-sys-error'' with: ''no spare global cells left''].
    (init < 0 or: [init >= n]) ifTrue: [^Lisp call: ''lm-sys-error'' with: ''bad unit entry''].
    [i < (Lisp call: ''oop-size'' with: strs)] whileTrue: [k := Lisp call: ''oop-at'' with: strs with: i. s := Lisp call: ''oop-at'' with: strs with: i + 1. ((Lisp call: ''int?'' with: k) not or: [((Lisp call: ''int-val'' with: k) < 0) or: [((Lisp call: ''int-val'' with: k) >= n) or: [(Lisp call: ''bytes-obj?'' with: s) not]]]) ifTrue: [^Lisp call: ''lm-sys-error'' with: ''bad string'']. p := Lisp call: ''xmalloc'' with: (Lisp call: ''oop-size'' with: s) + 1. Memory copyTo: p from: s + 24 count: (Lisp call: ''oop-size'' with: s). Memory at: ((code + 24) + (24 * (Lisp call: ''int-val'' with: k))) + 8 put: p. i := i + 2].
    r := Sys op: 64 p1: code + 24 l1: (Lisp call: ''oop-size'' with: code) p2: 0 l2: 0.
    r ~= origin ifTrue: [^Lisp call: ''lm-sys-error'' with: ''code rejected by the VM''].
    i := 0.
    [i < (Lisp call: ''oop-size'' with: (Lisp call: ''oop-at'' with: x with: 2))] whileTrue: [Lisp call: ''sb-reset!'' with: pa. Lisp call: ''dbg-sb-int!'' with: pa with: (Lisp call: ''int-val'' with: (Lisp call: ''oop-at'' with: (Lisp call: ''oop-at'' with: x with: 2) with: i)). Lisp call: ''sb-reset!'' with: pb. self lmSbWord: pb w: 44. self lmSbWord: pb w: (Lisp call: ''int-val'' with: (Lisp call: ''oop-at'' with: (Lisp call: ''oop-at'' with: x with: 2) with: i + 1)). self lmSbWord: pb w: 0. Sys op: 65 p1: (Lisp call: ''sb-str'' with: pa) l1: (Lisp call: ''sb-len'' with: pa) p2: (Lisp call: ''sb-str'' with: pb) l2: (Lisp call: ''sb-len'' with: pb). i := i + 2].
    i := 0.
    [i < (Lisp call: ''oop-size'' with: (Lisp call: ''oop-at'' with: x with: 4))] whileTrue: [Lisp call: ''dbg-sb-int!'' with: w with: (Lisp call: ''int-val'' with: (Lisp call: ''oop-at'' with: (Lisp call: ''oop-at'' with: x with: 4) with: i)). Lisp call: ''sb-putc!'' with: w with: 32. i := i + 1].
    s := Lisp call: ''oop-at'' with: x with: 1.
    r := Sys op: 70 p1: s + 24 l1: (Lisp call: ''oop-size'' with: s) p2: (Lisp call: ''sb-str'' with: w) l2: (Lisp call: ''sb-len'' with: w).
    r < 0 ifTrue: [^Lisp call: ''lm-sys-error'' with: ''bad unit metadata''].
    (Lisp at: ''dbg-ready'') = 1 ifTrue: [blob := Lisp call: ''xmalloc'' with: (Lisp call: ''oop-size'' with: s) + 1. Memory copyTo: blob from: s + 24 count: (Lisp call: ''oop-size'' with: s). self dbgMerge: blob].
    Lisp call: ''sb-free!'' with: pa.
    Lisp call: ''sb-free!'' with: pb.
    Lisp call: ''sb-free!'' with: w.
    fn := origin + init.
    v := fn value.
    Lisp call: ''gc-ensure!'' with: (Lisp call: ''lm-word-bytes'').
    ^Lisp call: ''lm-word'' with: v
  ]
  SysRtCli class >> dbgMerge: blob [
    <lisp: ''dbg-merge!''>
    Lisp at: ''dbg-buf'' put: blob.
    Lisp at: ''dbg-pos'' put: 6.
    Lisp call: ''dbg-read-files!''.
    Lisp call: ''dbg-read-functions!''.
    Lisp call: ''dbg-read-lines!''.
    Lisp call: ''dbg-read-globals!''.
    Lisp call: ''dbg-read-structs!''.
    ^0
  ]
  SysRtCli class >> stEval: src [
    <lisp: ''st-eval!''>
    "sans compilateur Smalltalk (noyau qui n''en a pas, avant la fin de l''amorçage) : arrêt, comme
     l''appel du compilateur Smalltalk écrit en Lisp retiré (épique #299, étape 10i-1)"
    (Lisp at: ''st-compiler'') = 1 ifTrue: [^self stEvalBySmalltalk: src].
    Sys trap: 9.
    ^0
  ]
  SysRtCli class >> stEvalBySmalltalk: src [
    <lisp: ''st-eval-by-smalltalk!''>
    | r |
    Lisp at: ''st-result'' put: (Lisp at: ''st-nil'').
    r := Lisp call: ''st-send1'' with: (Lisp call: ''oop-at'' with: (Lisp call: ''global-find'' with: ''StLoader'') with: 1) with: (Lisp call: ''st-symbol'' with: ''evaluate:'') with: (Lisp call: ''st-string'' with: src).
    ((Lisp at: ''st-abort'') = 0 and: [(Lisp call: ''ptr?'' with: r) and: [((Lisp call: ''oop-class'' with: r) = (Lisp at: ''cls-array'')) and: [(Lisp call: ''oop-size'' with: r) = 2]]]) ifTrue: [Lisp at: ''st-result'' put: (Lisp call: ''oop-at'' with: r with: 1). (Lisp call: ''oop-at'' with: r with: 0) = (Lisp at: ''st-true'') ifTrue: [^1]. ^0].
    ^0
  ]
  SysRtCli class >> stReplayChanges [
    <lisp: ''st-replay-changes!''>
    | text |
    self stEval: ''ChangeLog enabled: false. ChangeLog startupText''.
    (Lisp call: ''bytes-obj?'' with: (Lisp at: ''st-result'')) ifTrue: [text := Lisp call: ''oop-cstr'' with: (Lisp at: ''st-result''). (self stEval: text) = 0 ifTrue: [Lisp call: ''st-puts'' with: ''(journal des changements : erreur au rechargement)''. Lisp call: ''st-putc'' with: 10]].
    Lisp at: ''st-abort'' put: 0.
    ^self stEval: ''ChangeLog enabled: true. EvalHistory enabled: true. ClassHistoryStore enabled: true''
  ]
  SysRtCli class >> isBgLine: s [
    <lisp: ''bg-line?''>
    | n |
    n := Lisp call: ''strlen'' with: s.
    [n > 0 and: [(Memory u8At: s + (n - 1)) = 32 or: [(Memory u8At: s + (n - 1)) = 10]]] whileTrue: [n := n - 1].
    ^n > 1 and: [((Memory u8At: s + (n - 1)) = 38) and: [((Memory u8At: s + (n - 2)) = 38) not]]
  ]
  SysRtCli class >> stRepl [
    <lisp: ''st-repl!''>
    | go |
    Lisp at: ''repl-mode'' put: 1.
    self stReplayChanges.
    self stEval: ''Smalltalk enableInterrupts. LowSpaceWatcher start''.
    self stEval: ''Shell banner''.
    go := 1.
    [go and: [(Lisp at: ''st-quit'') not]] whileTrue: [Lisp call: ''sched-reset-main!''. Lisp at: ''st-abort'' put: 0. Lisp at: ''st-interrupted'' put: 0. self stEval: ''Shell readInput''. Lisp call: ''st-irq-unmask!''. (Lisp at: ''st-quit'') ifTrue: [go := 0] ifFalse: [((Lisp at: ''st-abort'') = 1 and: [(Lisp at: ''st-interrupted'')]) ifTrue: [0] ifFalse: [((Lisp at: ''st-abort'') = 1 or: [(Lisp call: ''bytes-obj?'' with: (Lisp at: ''st-result'')) not]) ifTrue: [go := 0] ifFalse: [Lisp call: ''global-define!'' with: ''_in'' with: (Lisp at: ''st-result''). Lisp at: ''st-abort'' put: 0. Lisp call: ''st-irq-key!'' with: self ctrlCKey. (self isBgLine: (Lisp call: ''oop-cstr'' with: (Lisp call: ''oop-at'' with: (Lisp call: ''global-find'' with: ''_in'') with: 1))) ifTrue: [self stEval: ''Shell runInBackground: _in''. Lisp at: ''load-ok'' put: 2] ifFalse: [Lisp at: ''load-ok'' put: (self stEval: (Lisp call: ''oop-cstr'' with: (Lisp call: ''oop-at'' with: (Lisp call: ''global-find'' with: ''_in'') with: 1)))]. Lisp call: ''st-irq-key!'' with: 0. Lisp call: ''st-irq-unmask!''. (Lisp at: ''st-quit'') ifTrue: [go := 0] ifFalse: [(Lisp at: ''load-ok'') = 2 ifTrue: [Lisp at: ''st-abort'' put: 0] ifFalse: [(Lisp at: ''load-ok'') = 1 ifTrue: [Lisp call: ''global-define!'' with: ''_'' with: (Lisp at: ''st-result''). Lisp at: ''st-abort'' put: 0. self stEval: ''Shell printResult: _''] ifFalse: [Lisp at: ''st-abort'' put: 0. self stEval: ''Shell failed'']]]]]]]
  ]
  SysRtCli class >> stGui [
    <lisp: ''st-gui!''>
    Lisp at: ''repl-mode'' put: 1.
    self stReplayChanges.
    self stEval: ''Smalltalk enableInterrupts. LowSpaceWatcher start''.
    ^self stEval: ''Desktop open''
  ]
  "pilote des harnais (tests/common/mod.rs, jusque-là écrit en Lisp : étape 10i-2) : élément 0 =
   « nk compilateur n seuil gc… opt voie » ; noyau chargé depuis l''objet (ou image reprise), puis
   chaque élément L (texte à charger), R (boucle interactive) ou G (bureau)"
  SysRtCli class >> testMain [
    <lisp: ''stt-main!''>
    | cfg nk after n stjit i s c |
    cfg := Lisp call: ''boot-item'' with: 0.
    nk := Lisp call: ''boot-int'' with: cfg with: 0.
    after := Lisp call: ''boot-int'' with: cfg with: 1.
    n := Lisp call: ''boot-int'' with: cfg with: 2.
    stjit := Lisp call: ''boot-int'' with: cfg with: 3.
    Lisp call: ''stjit-configure!'' with: stjit.
    (self bootImageLoad) = 0 ifTrue: [
      Lisp at: ''gc-heap-initial'' put: 16777216.
      Lisp call: ''om-init!'' with: 67108864.
      (Lisp call: ''st-load-kernel-items!'' with: nk) = 0 ifTrue: [Sys trap: 9].
      Lisp call: ''st-kernel-loaded!''.
      self bootImageSave].
    Lisp at: ''st-compiler'' put: after.
    "l''image garde le seuil du chargement du noyau : réglage du test"
    Lisp call: ''stjit-configure!'' with: stjit.
    Lisp at: ''stjit-emit'' put: (Lisp call: ''boot-int'' with: cfg with: 8).
    Lisp call: ''gc-configure!'' with: (Lisp call: ''boot-int'' with: cfg with: 4) with: (Lisp call: ''boot-int'' with: cfg with: 5) with: (Lisp call: ''boot-int'' with: cfg with: 6).
    Lisp call: ''opt-start!'' with: (Lisp call: ''boot-int'' with: cfg with: 7).
    i := 0.
    [i < n] whileTrue: [
      s := Lisp call: ''boot-item'' with: (1 + (2 * nk)) + i.
      c := Memory u8At: s.
      c = 76 ifTrue: [(Lisp call: ''st-load!'' with: s + 1) = 0 ifTrue: [Sys trap: 9]].
      c = 82 ifTrue: [Lisp call: ''st-repl!''].
      c = 71 ifTrue: [Lisp call: ''st-gui!''].
      i := i + 1].
    ^0
  ]
  SysRtCli class >> profileStart [
    <lisp: ''profile-start!''>
    <noinline>
    "repère du profileur (st --profile) : le comptage commence à son premier appel ; une vraie
     fonction, repérée à son entrée"
    ^0
  ]
  SysRtCli class >> bootImageLoad [
    <lisp: ''boot-image-load!''>
    | b |
    b := Lisp call: ''sb-new''.
    Lisp call: ''sb-int!'' with: b with: (Lisp at: ''heap-ptr'').
    ^Sys op: self bootOpLoad p1: (Lisp call: ''sb-str'' with: b) l1: (Lisp call: ''sb-len'' with: b) p2: 0 l2: 0
  ]
  SysRtCli class >> bootImageSave [
    <lisp: ''boot-image-save!''>
    | b |
    Lisp call: ''opt-before-image!''.
    Lisp call: ''gc-compact!''.
    b := Lisp call: ''sb-new''.
    Lisp call: ''sb-int!'' with: b with: (Lisp at: ''heap-ptr'').
    Lisp call: ''gc-image-skips!'' with: b.
    ^Sys op: self bootOpSave p1: (Lisp call: ''sb-str'' with: b) l1: (Lisp call: ''sb-len'' with: b) p2: 0 l2: 0
  ]
  SysRtCli class >> stCliMain [
    <lisp: ''st-cli-main!''>
    | cfg heap tmpl mode nk nl after amorce stjit heapMax warm opt opstats i |
    "réglages : un entier chacun, dans l''ordre de src/bin/st.rs ; le 13e (noyau --kernel) dit que
     seules les unités données viennent de l''objet du noyau : un noyau réduit (épique #203, #205)"
    cfg := Lisp call: ''boot-item'' with: 0.
    heap := Lisp call: ''boot-int'' with: cfg with: 0.
    tmpl := Lisp call: ''boot-int'' with: cfg with: 1.
    mode := Lisp call: ''boot-int'' with: cfg with: 2.
    nk := Lisp call: ''boot-int'' with: cfg with: 3.
    nl := Lisp call: ''boot-int'' with: cfg with: 4.
    after := Lisp call: ''boot-int'' with: cfg with: 5.
    amorce := Lisp call: ''boot-int'' with: cfg with: 6.
    stjit := Lisp call: ''boot-int'' with: cfg with: 7.
    heapMax := Lisp call: ''boot-int'' with: cfg with: 8.
    warm := Lisp call: ''boot-int'' with: cfg with: 9.
    opt := Lisp call: ''boot-int'' with: cfg with: 10.
    opstats := Lisp call: ''boot-int'' with: cfg with: 11.
    Lisp at: ''kernel-object-only'' put: (Lisp call: ''boot-int'' with: cfg with: 12).
    Lisp call: ''stjit-configure!'' with: stjit.
    (self bootImageLoad) = 0 ifTrue: [heapMax > heap ifTrue: [Lisp at: ''gc-heap-initial'' put: heap. Lisp call: ''om-init!'' with: heapMax] ifFalse: [Lisp call: ''om-init!'' with: heap]. tmpl = 0 ifTrue: [Lisp at: ''st-boot-template'' put: 0]. (Lisp call: ''st-load-kernel-items!'' with: nk) = 0 ifTrue: [Sys trap: 9]. Lisp call: ''st-kernel-loaded!''. amorce = 1 ifTrue: [Lisp call: ''st-send0'' with: (Lisp call: ''oop-at'' with: (Lisp call: ''global-find'' with: ''StCompiler'') with: 1) with: (Lisp call: ''st-symbol'' with: ''recompileKernel'')]. warm = 1 ifTrue: [Lisp call: ''st-send0'' with: (Lisp call: ''oop-at'' with: (Lisp call: ''global-find'' with: ''Platform'') with: 1) with: (Lisp call: ''st-symbol'' with: ''warmUpBinaryImage'')]. self noteRecipe: (1 + (2 * nk)) + nl. self bootImageSave].
    Lisp call: ''stjit-configure!'' with: stjit.
    Lisp at: ''st-compiler'' put: (after = 1 ifTrue: [1] ifFalse: [0]).
    Lisp call: ''opt-start!'' with: opt.
    self profileStart.
    opstats = 1 ifTrue: [Lisp call: ''opst-start!''].
    i := 0.
    [i < nl] whileTrue: [(Lisp call: ''st-load!'' with: (Lisp call: ''boot-item'' with: (1 + (2 * nk)) + i)) = 0 ifTrue: [Sys trap: 9]. i := i + 1].
    Lisp call: ''opst-report!''.
    mode = 2 ifTrue: [^self stGui].
    mode = 1 ifTrue: [^self stRepl].
    ^0
  ]
  "recette de l''image (épique #203) : l''élément de démarrage i (celui qui suit les sources
   tardives), s''il existe, est son texte ; noté par ImageRecipe avant l''écriture de l''image"
  SysRtCli class >> noteRecipe: i [
    | t s c |
    t := Lisp call: ''boot-item'' with: i.
    t = 0 ifTrue: [^0].
    (Lisp call: ''global-find'' with: ''ImageRecipe'') = 0 ifTrue: [^0].
    s := Lisp call: ''st-string'' with: t.
    c := Lisp call: ''global-find'' with: ''ImageRecipe''.
    Lisp call: ''st-send1'' with: (Lisp call: ''oop-at'' with: c with: 1) with: (Lisp call: ''st-symbol'' with: ''noteBootText:'') with: s.
    ^1
  ]
  SysRtCli class >> bootOpLoad [ <constant> ^58 ]
  SysRtCli class >> bootOpSave [ <constant> ^59 ]
  SysRtCli class >> ctrlCKey [ <constant> ^67108963 ]
]' ]
  SysRuntime class >> initSource [ ^'SysModule subclass: SysRtInit [
  "niveau principal du runtime, une fonction par fichier dans l ordre du chargement (étape 10h-5b) :
   les globales calculées et les formes du niveau principal de chaque fichier Lisp (hors compilateur
   Smalltalk écrit en Lisp) ; leurs valeurs constantes sont dans SysRuntime globalsSource"
  SysRtInit class >> defOp: name kind: kind [
    <lisp: ''def-op!''>
    Lisp call: ''vec-push!'' with: (Lisp at: ''op-names'') with: name.
    ^Lisp call: ''vec-push!'' with: (Lisp at: ''op-kinds'') with: kind
  ]
  SysRtInit class >> initstdlib [
    <lisp: ''init@stdlib''>
    Lisp at: ''heap-ptr'' put: (Memory heapBase)
  ]
  SysRtInit class >> initdebug [
    <lisp: ''init@debug''>
    Lisp at: ''dbg-mnemonics-text'' put: ''nop halt push pop dup print putchar readkey flush termsize sti cli set_handler raise set_irq_key set_quantum clock idle idle_quiet input_ready sys trap add sub mul div mod neg add_ovf sub_ovf mul_ovf and or xor not shl shr shru eq neq gt gte lt lte jump jmp_if_true jmp_if_false alloc free load_local store_local load store load8 load16 load32 load8s load16s load32s store8 store16 store32 mem_copy mem_fill mem_cmp str_len mem_find mem_hash cas xchg fetch_add fetch_and fetch_or fetch_xor call ret call_indirect fp fadd fsub fmul fdiv fneg flt flte feq itof ftoi fmath fbin ftotext texttof jump_table irq_wanted''.
    Lisp at: ''dbg-operand-kinds'' put: ''0010000000000000000002000000000000000000000033322110000000000000000000000042200000000000000020''.
    Lisp at: ''dbg-never'' put: 0
  ]
  SysRtInit class >> init15Gc [
    <lisp: ''init@15-gc''>
    Lisp at: ''gc-pause-max'' put: (Lisp call: ''xmalloc'' with: 8 * self gcPauseKinds)
  ]
  SysRtInit class >> init16Probes [
    <lisp: ''init@16-probes''>
    Lisp at: ''probe-buf'' put: (Lisp call: ''xmalloc'' with: (8 * self probeCap) * self probeWidth)
  ]
  SysRtInit class >> init20Bytecode [
    <lisp: ''init@20-bytecode''>
    Lisp at: ''op-names'' put: (Lisp call: ''vec-new'').
    Lisp at: ''op-kinds'' put: (Lisp call: ''vec-new'').
    Lisp call: ''def-op!'' with: ''PUSH_SELF'' with: 0.
    Lisp call: ''def-op!'' with: ''PUSH_NIL'' with: 0.
    Lisp call: ''def-op!'' with: ''PUSH_TRUE'' with: 0.
    Lisp call: ''def-op!'' with: ''PUSH_FALSE'' with: 0.
    Lisp call: ''def-op!'' with: ''PUSH_LIT'' with: 1.
    Lisp call: ''def-op!'' with: ''PUSH_TEMP'' with: 1.
    Lisp call: ''def-op!'' with: ''PUSH_IVAR'' with: 1.
    Lisp call: ''def-op!'' with: ''PUSH_GLOBAL'' with: 1.
    Lisp call: ''def-op!'' with: ''PUSH_OUTER'' with: 2.
    Lisp call: ''def-op!'' with: ''STORE_TEMP'' with: 1.
    Lisp call: ''def-op!'' with: ''STORE_IVAR'' with: 1.
    Lisp call: ''def-op!'' with: ''STORE_GLOBAL'' with: 1.
    Lisp call: ''def-op!'' with: ''STORE_OUTER'' with: 2.
    Lisp call: ''def-op!'' with: ''POP'' with: 0.
    Lisp call: ''def-op!'' with: ''DUP'' with: 0.
    Lisp call: ''def-op!'' with: ''SEND'' with: 2.
    Lisp call: ''def-op!'' with: ''SUPER_SEND'' with: 2.
    Lisp call: ''def-op!'' with: ''RETURN_TOP'' with: 0.
    Lisp call: ''def-op!'' with: ''RETURN_SELF'' with: 0.
    Lisp call: ''def-op!'' with: ''BLOCK_RETURN'' with: 0.
    Lisp call: ''def-op!'' with: ''JUMP'' with: 3.
    Lisp call: ''def-op!'' with: ''JUMP_FALSE'' with: 3.
    Lisp call: ''def-op!'' with: ''JUMP_TRUE'' with: 3.
    Lisp call: ''def-op!'' with: ''PUSH_BLOCK'' with: 1.
    Lisp call: ''def-op!'' with: ''IRQ_RETURN'' with: 0.
    Lisp call: ''def-op!'' with: ''DISCARD_RETURN'' with: 0.
    Lisp call: ''def-op!'' with: ''SEND_ARITH'' with: 2.
    Lisp call: ''def-op!'' with: ''RETURN_HOME'' with: 0.
    Lisp call: ''def-op!'' with: ''SEND_SPECIAL'' with: 2.
    Lisp call: ''def-op!'' with: ''TEST_CLASS'' with: 1.
    Lisp call: ''def-op!'' with: ''PUSH_IVAR_OF'' with: 2.
    Lisp call: ''def-op!'' with: ''STORE_IVAR_OF'' with: 2.
    Lisp call: ''def-op!'' with: ''PUSH_CONTEXT'' with: 0.
    Lisp call: ''def-op!'' with: ''INT_ARITH'' with: 2.
    Lisp at: ''arith-ops'' put: (Lisp call: ''vec-new'').
    Lisp call: ''vec-push!'' with: (Lisp at: ''arith-ops'') with: ''+''.
    Lisp call: ''vec-push!'' with: (Lisp at: ''arith-ops'') with: ''-''.
    Lisp call: ''vec-push!'' with: (Lisp at: ''arith-ops'') with: ''<''.
    Lisp call: ''vec-push!'' with: (Lisp at: ''arith-ops'') with: ''>''.
    Lisp call: ''vec-push!'' with: (Lisp at: ''arith-ops'') with: ''<=''.
    Lisp call: ''vec-push!'' with: (Lisp at: ''arith-ops'') with: ''>=''.
    Lisp call: ''vec-push!'' with: (Lisp at: ''arith-ops'') with: ''=''.
    Lisp call: ''vec-push!'' with: (Lisp at: ''arith-ops'') with: ''~=''.
    Lisp call: ''vec-push!'' with: (Lisp at: ''arith-ops'') with: ''*''.
    Lisp call: ''vec-push!'' with: (Lisp at: ''arith-ops'') with: ''==''.
    Lisp at: ''special-sels'' put: (Lisp call: ''vec-new'').
    Lisp call: ''vec-push!'' with: (Lisp at: ''special-sels'') with: ''at:''.
    Lisp call: ''vec-push!'' with: (Lisp at: ''special-sels'') with: ''at:put:''.
    Lisp call: ''vec-push!'' with: (Lisp at: ''special-sels'') with: ''size''.
    Lisp call: ''vec-push!'' with: (Lisp at: ''special-sels'') with: ''basicAt:''.
    Lisp call: ''vec-push!'' with: (Lisp at: ''special-sels'') with: ''basicAt:put:''.
    Lisp call: ''vec-push!'' with: (Lisp at: ''special-sels'') with: ''basicSize''.
    Lisp call: ''vec-push!'' with: (Lisp at: ''special-sels'') with: ''class''.
    Lisp call: ''vec-push!'' with: (Lisp at: ''special-sels'') with: ''\\''.
    Lisp call: ''vec-push!'' with: (Lisp at: ''special-sels'') with: ''//''.
    Lisp call: ''vec-push!'' with: (Lisp at: ''special-sels'') with: ''bitAnd:''.
    Lisp call: ''vec-push!'' with: (Lisp at: ''special-sels'') with: ''bitOr:''.
    Lisp call: ''vec-push!'' with: (Lisp at: ''special-sels'') with: ''bitXor:''.
    Lisp call: ''vec-push!'' with: (Lisp at: ''special-sels'') with: ''bitShift:''
  ]
  SysRtInit class >> init21Primtable [
    <lisp: ''init@21-primtable''>
    Lisp call: ''prim-table-init!''.
    Lisp at: ''prim-group'' put: (Lisp call: ''xmalloc'' with: self primTableSize).
    Lisp at: ''prim-direct'' put: (Lisp call: ''xmalloc'' with: self primTableSize).
    Lisp call: ''prim-def!'' with: 1 with: ''smallIntegerAdd'' with: 0 with: 1.
    Lisp call: ''prim-def!'' with: 2 with: ''smallIntegerSub'' with: 0 with: 1.
    Lisp call: ''prim-def!'' with: 3 with: ''smallIntegerMul'' with: 0 with: 1.
    Lisp call: ''prim-def!'' with: 4 with: ''smallIntegerFloorDiv'' with: 0 with: 1.
    Lisp call: ''prim-def!'' with: 5 with: ''smallIntegerRem'' with: 0 with: 1.
    Lisp call: ''prim-def!'' with: 6 with: ''smallIntegerLt'' with: 0 with: 1.
    Lisp call: ''prim-def!'' with: 7 with: ''smallIntegerGt'' with: 0 with: 1.
    Lisp call: ''prim-def!'' with: 8 with: ''smallIntegerLe'' with: 0 with: 1.
    Lisp call: ''prim-def!'' with: 9 with: ''smallIntegerGe'' with: 0 with: 1.
    Lisp call: ''prim-def!'' with: 10 with: ''smallIntegerEq'' with: 0 with: 1.
    Lisp call: ''prim-def!'' with: 11 with: ''smallIntegerNe'' with: 0 with: 1.
    Lisp call: ''prim-def!'' with: 12 with: ''smallIntegerBitAnd'' with: 0 with: 1.
    Lisp call: ''prim-def!'' with: 13 with: ''smallIntegerBitOr'' with: 0 with: 1.
    Lisp call: ''prim-def!'' with: 14 with: ''smallIntegerBitXor'' with: 0 with: 1.
    Lisp call: ''prim-def!'' with: 15 with: ''smallIntegerBitShift'' with: 0 with: 1.
    Lisp call: ''prim-def!'' with: 16 with: ''smallIntegerQuo'' with: 0 with: 1.
    Lisp call: ''prim-def!'' with: 20 with: ''objectIdentical'' with: 0 with: 1.
    Lisp call: ''prim-def!'' with: 21 with: ''objectClass'' with: 0 with: 1.
    Lisp call: ''prim-def!'' with: 22 with: ''objectBasicSize'' with: 0 with: 1.
    Lisp call: ''prim-def!'' with: 23 with: ''objectBasicAt'' with: 0 with: 1.
    Lisp call: ''prim-def!'' with: 24 with: ''objectBasicAtPut'' with: 0 with: 1.
    Lisp call: ''prim-def!'' with: 27 with: ''objectPerform'' with: 0 with: 1.
    Lisp call: ''prim-def!'' with: 28 with: ''objectPerformWith'' with: 0 with: 1.
    Lisp call: ''prim-def!'' with: 29 with: ''objectPerformWithWith'' with: 0 with: 1.
    Lisp call: ''prim-def!'' with: 30 with: ''stringHash'' with: 0 with: 2.
    Lisp call: ''prim-def!'' with: 31 with: ''stringEq'' with: 0 with: 2.
    Lisp call: ''prim-def!'' with: 34 with: ''stringAsSymbol'' with: 0 with: 2.
    Lisp call: ''prim-def!'' with: 35 with: ''symbolAsString'' with: 0 with: 2.
    Lisp call: ''prim-def!'' with: 40 with: ''classBasicNew'' with: 0 with: 1.
    Lisp call: ''prim-def!'' with: 41 with: ''classBasicNewSized'' with: 0 with: 1.
    Lisp call: ''prim-def!'' with: 50 with: ''objectPutChar'' with: 1 with: 1.
    Lisp call: ''prim-def!'' with: 51 with: ''objectPrintInt'' with: 1 with: 1.
    Lisp call: ''prim-def!'' with: 52 with: ''objectPutString'' with: 1 with: 2.
    Lisp call: ''prim-def!'' with: 60 with: ''characterValue'' with: 0 with: 2.
    Lisp call: ''prim-def!'' with: 71 with: ''classSuperclass'' with: 0 with: 2.
    Lisp call: ''prim-def!'' with: 72 with: ''className'' with: 0 with: 2.
    Lisp call: ''prim-def!'' with: 73 with: ''metaclassSoleInstance'' with: 0 with: 2.
    Lisp call: ''prim-def!'' with: 74 with: ''behaviorSubclassMirror'' with: 3 with: 2.
    Lisp call: ''prim-def!'' with: 75 with: ''classCanUnderstand'' with: 0 with: 2.
    Lisp call: ''prim-def!'' with: 77 with: ''behaviorAddInstVarNamesMirror'' with: 3 with: 2.
    Lisp call: ''prim-def!'' with: 80 with: ''systemDictionaryAtPut'' with: 2 with: 2.
    Lisp call: ''prim-def!'' with: 81 with: ''systemDictionaryAt'' with: 2 with: 2.
    Lisp call: ''prim-def!'' with: 82 with: ''systemDictionaryIncludesKey'' with: 2 with: 2.
    Lisp call: ''prim-def!'' with: 90 with: ''objectError'' with: 0 with: 2.
    Lisp call: ''prim-def!'' with: 91 with: ''objectDnu'' with: 0 with: 2.
    Lisp call: ''prim-def!'' with: 92 with: ''objectBacktrace'' with: 0 with: 2.
    Lisp call: ''prim-def!'' with: 93 with: ''systemDictionaryGcAtOnce'' with: 0 with: 2.
    Lisp call: ''prim-def!'' with: 95 with: ''objectShallowCopy'' with: 0 with: 2.
    Lisp call: ''prim-def!'' with: 96 with: ''largePositiveIntegerBytesFromToWith'' with: 0 with: 2.
    Lisp call: ''prim-def!'' with: 97 with: ''objectIdentityHash'' with: 0 with: 2.
    Lisp call: ''prim-def!'' with: 100 with: ''blockValue0'' with: 0 with: 0.
    Lisp call: ''prim-def!'' with: 101 with: ''blockValue1'' with: 0 with: 0.
    Lisp call: ''prim-def!'' with: 102 with: ''blockValue2'' with: 0 with: 0.
    Lisp call: ''prim-def!'' with: 103 with: ''blockValue3'' with: 0 with: 0.
    Lisp call: ''prim-def!'' with: 104 with: ''blockValue4'' with: 0 with: 0.
    Lisp call: ''prim-def!'' with: 110 with: ''blockClosureNewProcess'' with: 0 with: 3.
    Lisp call: ''prim-def!'' with: 111 with: ''processResume'' with: 0 with: 3.
    Lisp call: ''prim-def!'' with: 112 with: ''processSuspend'' with: 0 with: 3.
    Lisp call: ''prim-def!'' with: 113 with: ''processTerminate'' with: 0 with: 3.
    Lisp call: ''prim-def!'' with: 115 with: ''processPriority'' with: 0 with: 3.
    Lisp call: ''prim-def!'' with: 116 with: ''processSchedulerYield'' with: 0 with: 3.
    Lisp call: ''prim-def!'' with: 117 with: ''processSchedulerActiveProcess'' with: 0 with: 3.
    Lisp call: ''prim-def!'' with: 118 with: ''semaphoreSignal'' with: 0 with: 3.
    Lisp call: ''prim-def!'' with: 119 with: ''semaphoreWait'' with: 0 with: 3.
    Lisp call: ''prim-def!'' with: 120 with: ''blockClosureOnDoHandler'' with: 0 with: 0.
    Lisp call: ''prim-def!'' with: 122 with: ''contextUnwindValue'' with: 0 with: 3.
    Lisp call: ''prim-def!'' with: 123 with: ''blockClosureEnsure'' with: 0 with: 0.
    Lisp call: ''prim-def!'' with: 124 with: ''blockClosureIfCurtailed'' with: 0 with: 0.
    Lisp call: ''prim-def!'' with: 125 with: ''objectContext'' with: 0 with: 3.
    Lisp call: ''prim-def!'' with: 126 with: ''contextReturnValue'' with: 0 with: 3.
    Lisp call: ''prim-def!'' with: 130 with: ''terminalReadEvent'' with: 7 with: 3.
    Lisp call: ''prim-def!'' with: 131 with: ''terminalFlush'' with: 7 with: 3.
    Lisp call: ''prim-def!'' with: 132 with: ''terminalSizeCode'' with: 7 with: 3.
    Lisp call: ''prim-def!'' with: 133 with: ''systemDictionaryGlobalNames'' with: 2 with: 3.
    Lisp call: ''prim-def!'' with: 134 with: ''fsSys'' with: 6 with: 3.
    Lisp call: ''prim-def!'' with: 135 with: ''fsFetch'' with: 0 with: 3.
    Lisp call: ''prim-def!'' with: 136 with: ''objectFail'' with: 0 with: 3.
    Lisp call: ''prim-def!'' with: 140 with: ''compilerCompileFor'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 141 with: ''compiledMethodValueWithReceiver'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 142 with: ''behaviorRemoveSelectorMirror'' with: 3 with: 4.
    Lisp call: ''prim-def!'' with: 143 with: ''behaviorCompileMirror'' with: 3 with: 4.
    Lisp call: ''prim-def!'' with: 144 with: ''objectInstVarAt'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 145 with: ''objectInstVarAtPut'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 146 with: ''objectInstSize'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 148 with: ''systemDictionaryAllClasses'' with: 2 with: 4.
    Lisp call: ''prim-def!'' with: 149 with: ''systemDictionaryClassGeneration'' with: 2 with: 4.
    Lisp call: ''prim-def!'' with: 150 with: ''arrayFromToPut'' with: 0 with: 5.
    Lisp call: ''prim-def!'' with: 151 with: ''screenTextAttrClip'' with: 0 with: 5.
    Lisp call: ''prim-def!'' with: 152 with: ''screenRender'' with: 0 with: 5.
    Lisp call: ''prim-def!'' with: 153 with: ''screenFillValue'' with: 0 with: 5.
    Lisp call: ''prim-def!'' with: 154 with: ''screenLinesFromWidth'' with: 0 with: 5.
    Lisp call: ''prim-def!'' with: 155 with: ''stringColumnsUpTo'' with: 0 with: 5.
    Lisp call: ''prim-def!'' with: 156 with: ''stringByteIndexOfColumn'' with: 0 with: 5.
    Lisp call: ''prim-def!'' with: 157 with: ''stringCompare'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 158 with: ''systemDictionaryInterruptEnable'' with: 7 with: 6.
    Lisp call: ''prim-def!'' with: 159 with: ''objectAtomicMask'' with: 0 with: 6.
    Lisp call: ''prim-def!'' with: 160 with: ''systemDictionaryInterruptKey'' with: 7 with: 6.
    Lisp call: ''prim-def!'' with: 161 with: ''systemDictionaryRaise'' with: 7 with: 6.
    Lisp call: ''prim-def!'' with: 162 with: ''userInterruptInterrupted'' with: 7 with: 6.
    Lisp call: ''prim-def!'' with: 163 with: ''systemExitQuit'' with: 7 with: 6.
    Lisp call: ''prim-def!'' with: 164 with: ''processSchedulerTimeSlice'' with: 7 with: 3.
    Lisp call: ''prim-def!'' with: 165 with: ''processSchedulerIdle'' with: 7 with: 3.
    Lisp call: ''prim-def!'' with: 166 with: ''delaySchedule'' with: 0 with: 3.
    Lisp call: ''prim-def!'' with: 167 with: ''delayClock'' with: 0 with: 3.
    Lisp call: ''prim-def!'' with: 168 with: ''processPrepareTermination'' with: 0 with: 3.
    Lisp call: ''prim-def!'' with: 169 with: ''fsSysDir'' with: 6 with: 3.
    Lisp call: ''prim-def!'' with: 170 with: ''stringNormalizePath'' with: 0 with: 3.
    Lisp call: ''prim-def!'' with: 171 with: ''processInject'' with: 4 with: 3.
    Lisp call: ''prim-def!'' with: 172 with: ''terminalInputReady'' with: 0 with: 3.
    Lisp call: ''prim-def!'' with: 173 with: ''terminalWaitInput'' with: 7 with: 3.
    Lisp call: ''prim-def!'' with: 174 with: ''processSchedulerMainProcess'' with: 0 with: 3.
    Lisp call: ''prim-def!'' with: 175 with: ''terminalWakeInput'' with: 7 with: 3.
    Lisp call: ''prim-def!'' with: 176 with: ''contextRestart'' with: 4 with: 4.
    Lisp call: ''prim-def!'' with: 177 with: ''fsSysDirEnv'' with: 6 with: 3.
    Lisp call: ''prim-def!'' with: 178 with: ''stringIndexOfSubstringStartingAt'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 179 with: ''highlighterScanState'' with: 0 with: 5.
    Lisp call: ''prim-def!'' with: 180 with: ''screenRecolorLineAttrs'' with: 0 with: 5.
    Lisp call: ''prim-def!'' with: 181 with: ''modelEnvironmentParse'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 182 with: ''modelEnvironmentParseMethod'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 183 with: ''modelClassMirrorCheckIvarsClassVars'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 184 with: ''behaviorOwnMethodAt'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 185 with: ''behaviorClassVariablesMirror'' with: 3 with: 4.
    Lisp call: ''prim-def!'' with: 186 with: ''behaviorReshapeMirror'' with: 3 with: 4.
    Lisp call: ''prim-def!'' with: 187 with: ''arrayBecomeForward'' with: 5 with: 4.
    Lisp call: ''prim-def!'' with: 188 with: ''systemDictionaryRemoveKeyMirror'' with: 3 with: 4.
    Lisp call: ''prim-def!'' with: 189 with: ''heapWalkerWalkLimit'' with: 5 with: 4.
    Lisp call: ''prim-def!'' with: 190 with: ''processAllProcesses'' with: 4 with: 4.
    Lisp call: ''prim-def!'' with: 200 with: ''changesParseCommands'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 205 with: ''systemDictionaryLoadSourceMirror'' with: 3 with: 7.
    Lisp call: ''prim-def!'' with: 207 with: ''worldKernelSource'' with: 0 with: 7.
    Lisp call: ''prim-def!'' with: 208 with: ''worldKernelNames'' with: 0 with: 7.
    Lisp call: ''prim-def!'' with: 209 with: ''systemDictionaryIsInContainer'' with: 0 with: 7.
    Lisp call: ''prim-def!'' with: 210 with: ''systemDictionaryLispMemory'' with: 0 with: 7.
    Lisp call: ''prim-def!'' with: 211 with: ''worldBootTemplateWanted'' with: 0 with: 7.
    Lisp call: ''prim-def!'' with: 212 with: ''stringIndexOfSubstringIgnoringCase'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 213 with: ''objectDbWatch'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 214 with: ''objectDbIsWatched'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 215 with: ''objectDBTakeDirty'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 216 with: ''objectDBDirtyCapacity'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 217 with: ''objectDBDirtyRaise'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 218 with: ''stringHexToBytes'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 219 with: ''dbCodecFillBytesAt'' with: 5 with: 4.
    Lisp call: ''prim-def!'' with: 220 with: ''dbCodecRefsOfSlotsFormat'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 221 with: ''dbCodecEncodeIdSlots'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 222 with: ''dbCodecRefsInAtFields'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 223 with: ''integerPrintString'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 224 with: ''arrayBSearchCountInner'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 225 with: ''integerReadFromRadix'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 226 with: ''objectInstVarAtCompareAndSwapWith'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 227 with: ''objectBasicAtCompareAndSwapWith'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 228 with: ''objectInstVarAtSwap'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 229 with: ''objectBasicAtSwap'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 230 with: ''objectInstVarAtFetchAdd'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 231 with: ''objectBasicAtFetchAdd'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 233 with: ''stringSpanMaskFrom'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 234 with: ''stringCountFromTo'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 235 with: ''stringSymbolFromTo'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 237 with: ''stCompilerGlobalAtCreate'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 238 with: ''behaviorInstallSelectorMirror'' with: 3 with: 4.
    Lisp call: ''prim-def!'' with: 240 with: ''stLoaderLoadErrorMessage'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 241 with: ''compilerUseSmalltalk'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 242 with: ''compiledMethodRunWithReceiver'' with: 3 with: 4.
    Lisp call: ''prim-def!'' with: 243 with: ''stLoaderQuitting'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 244 with: ''compilerSourceLimit'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 245 with: ''lispEnvironmentQueryWith'' with: 8 with: 8.
    Lisp call: ''prim-def!'' with: 250 with: ''stringSplitNul'' with: 0 with: 8.
    Lisp call: ''prim-def!'' with: 251 with: ''stringStatFieldsAtNamed'' with: 0 with: 8.
    Lisp call: ''prim-def!'' with: 252 with: ''stringUtf8Info'' with: 0 with: 5.
    Lisp call: ''prim-def!'' with: 253 with: ''stringCodePoints'' with: 0 with: 5.
    Lisp call: ''prim-def!'' with: 254 with: ''stringFromCodePoints'' with: 0 with: 5.
    Lisp call: ''prim-def!'' with: 255 with: ''stringUtf8Case'' with: 0 with: 5.
    Lisp call: ''prim-def!'' with: 256 with: ''characterUnicode'' with: 0 with: 5.
    Lisp call: ''prim-def!'' with: 257 with: ''stringUtf8Reverse'' with: 0 with: 5.
    Lisp call: ''prim-def!'' with: 258 with: ''stringByteIndexOfCodePoint'' with: 0 with: 5.
    Lisp call: ''prim-def!'' with: 259 with: ''stringCodePointAt'' with: 0 with: 5.
    Lisp call: ''prim-def!'' with: 260 with: ''characterEq'' with: 0 with: 5.
    Lisp call: ''prim-def!'' with: 261 with: ''stringCharStepBy'' with: 0 with: 5.
    Lisp call: ''prim-def!'' with: 262 with: ''stringCommonPrefix'' with: 0 with: 5.
    Lisp call: ''prim-def!'' with: 263 with: ''stringCommonSuffix'' with: 0 with: 5.
    Lisp call: ''prim-def!'' with: 264 with: ''stringNewlinesFromTo'' with: 0 with: 5.
    Lisp call: ''prim-def!'' with: 265 with: ''systemDictionaryGcStats'' with: 0 with: 2.
    Lisp call: ''prim-def!'' with: 266 with: ''systemDictionaryCompact'' with: 0 with: 2.
    Lisp call: ''prim-def!'' with: 267 with: ''profilerStartCounts'' with: 8 with: 9.
    Lisp call: ''prim-def!'' with: 268 with: ''profilerStop'' with: 8 with: 9.
    Lisp call: ''prim-def!'' with: 269 with: ''profilerData'' with: 8 with: 9.
    Lisp call: ''prim-def!'' with: 270 with: ''profilerIsRunning'' with: 8 with: 9.
    Lisp call: ''prim-def!'' with: 271 with: ''screenBlitClip'' with: 0 with: 5.
    Lisp call: ''prim-def!'' with: 272 with: ''vmWorldSpawn'' with: 9 with: 10.
    Lisp call: ''prim-def!'' with: 273 with: ''vmWorldSendBytes'' with: 0 with: 10.
    Lisp call: ''prim-def!'' with: 274 with: ''vmWorldReceive'' with: 0 with: 10.
    Lisp call: ''prim-def!'' with: 275 with: ''vmWorldState'' with: 0 with: 10.
    Lisp call: ''prim-def!'' with: 276 with: ''vmWorldKill'' with: 0 with: 10.
    Lisp call: ''prim-def!'' with: 277 with: ''vmWorldFailure'' with: 0 with: 10.
    Lisp call: ''prim-def!'' with: 278 with: ''vmWorldBudget'' with: 0 with: 10.
    Lisp call: ''prim-def!'' with: 279 with: ''vmWorldSeal'' with: 9 with: 10.
    Lisp call: ''prim-def!'' with: 280 with: ''vmWorldCompileRequest'' with: 9 with: 10.
    Lisp call: ''prim-def!'' with: 281 with: ''vmWorldLispUsed'' with: 0 with: 10.
    Lisp call: ''prim-def!'' with: 282 with: ''vmWorldDie'' with: 9 with: 10.
    Lisp call: ''prim-def!'' with: 283 with: ''vmWorldBootSourcesSize'' with: 9 with: 10.
    Lisp call: ''prim-def!'' with: 284 with: ''wireEncode'' with: 0 with: 10.
    Lisp call: ''prim-def!'' with: 285 with: ''wireDecode'' with: 0 with: 10.
    Lisp call: ''prim-def!'' with: 286 with: ''weakRefNew'' with: 0 with: 10.
    Lisp call: ''prim-def!'' with: 287 with: ''weakRefGet'' with: 0 with: 10.
    Lisp call: ''prim-def!'' with: 288 with: ''weakRefFree'' with: 0 with: 10.
    Lisp call: ''prim-def!'' with: 289 with: ''weakRefFinalizer'' with: 0 with: 10.
    Lisp call: ''prim-def!'' with: 290 with: ''weakRefClearedCount'' with: 0 with: 10.
    Lisp call: ''prim-def!'' with: 291 with: ''vmWorldLinkWith'' with: 9 with: 10.
    Lisp call: ''prim-def!'' with: 292 with: ''debugSessionStopBlock'' with: 0 with: 10.
    Lisp call: ''prim-def!'' with: 293 with: ''debugSessionStepContextFloor'' with: 0 with: 10.
    Lisp call: ''prim-def!'' with: 294 with: ''debugSessionRunToMethodFloor'' with: 0 with: 10.
    Lisp call: ''prim-def!'' with: 295 with: ''debugSessionStopContext'' with: 0 with: 10.
    Lisp call: ''prim-def!'' with: 296 with: ''debugSessionStepOff'' with: 0 with: 10.
    Lisp call: ''prim-def!'' with: 297 with: ''arrayAllStringsMax'' with: 0 with: 10.
    Lisp call: ''prim-def!'' with: 298 with: ''arrayBecome'' with: 5 with: 4.
    Lisp call: ''prim-def!'' with: 299 with: ''systemOrganizerTakeLoaded'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 300 with: ''vmWorldVmOpArgs'' with: 9 with: 10.
    Lisp call: ''prim-def!'' with: 301 with: ''compiledMethodVerifyIn'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 302 with: ''objectIsReadOnlyObject'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 303 with: ''structureMirrorSystem'' with: 10 with: 4.
    Lisp call: ''prim-def!'' with: 304 with: ''structureMirrorAttenuateTo'' with: 10 with: 4.
    Lisp call: ''prim-def!'' with: 305 with: ''structureMirrorRevoke'' with: 10 with: 4.
    Lisp call: ''prim-def!'' with: 306 with: ''structureMirrorAllows'' with: 3 with: 4.
    Lisp call: ''prim-def!'' with: 307 with: ''structureMirrorUnsafeAtOfPut'' with: 10 with: 4.
    Lisp call: ''prim-def!'' with: 308 with: ''structureMirrorUnsafeWriteCount'' with: 10 with: 4.
    Lisp call: ''prim-def!'' with: 309 with: ''processSetVat'' with: 0 with: 3.
    Lisp call: ''prim-def!'' with: 310 with: ''vatSymbolsImports'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 311 with: ''vatSymbolsIntern'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 312 with: ''vatSetSymbols'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 313 with: ''symbolGlobalNamed'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 314 with: ''behaviorPrivateSubclassMirror'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 315 with: ''processAllocBudget'' with: 0 with: 3.
    Lisp call: ''prim-def!'' with: 316 with: ''processAllocatedBytes'' with: 0 with: 3.
    Lisp call: ''prim-def!'' with: 317 with: ''vatRetained'' with: 10 with: 4.
    Lisp call: ''prim-def!'' with: 318 with: ''vatDenialLog'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 319 with: ''capabilitySystem'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 320 with: ''floatAdd'' with: 0 with: 11.
    Lisp call: ''prim-def!'' with: 321 with: ''floatSub'' with: 0 with: 11.
    Lisp call: ''prim-def!'' with: 322 with: ''floatMul'' with: 0 with: 11.
    Lisp call: ''prim-def!'' with: 323 with: ''floatDiv'' with: 0 with: 11.
    Lisp call: ''prim-def!'' with: 324 with: ''floatLt'' with: 0 with: 11.
    Lisp call: ''prim-def!'' with: 325 with: ''floatGt'' with: 0 with: 11.
    Lisp call: ''prim-def!'' with: 326 with: ''floatLe'' with: 0 with: 11.
    Lisp call: ''prim-def!'' with: 327 with: ''floatGe'' with: 0 with: 11.
    Lisp call: ''prim-def!'' with: 328 with: ''floatEq'' with: 0 with: 11.
    Lisp call: ''prim-def!'' with: 329 with: ''floatNe'' with: 0 with: 11.
    Lisp call: ''prim-def!'' with: 330 with: ''floatTruncated'' with: 0 with: 11.
    Lisp call: ''prim-def!'' with: 331 with: ''integerAsFloat'' with: 0 with: 11.
    Lisp call: ''prim-def!'' with: 332 with: ''floatPrintString'' with: 0 with: 11.
    Lisp call: ''prim-def!'' with: 333 with: ''floatMath'' with: 0 with: 11.
    Lisp call: ''prim-def!'' with: 334 with: ''floatReadFrom'' with: 0 with: 11.
    Lisp call: ''prim-def!'' with: 335 with: ''floatBinWith'' with: 0 with: 11.
    Lisp call: ''prim-def!'' with: 336 with: ''floatHash'' with: 0 with: 11.
    Lisp call: ''prim-def!'' with: 337 with: ''integerDigitAddNegative'' with: 0 with: 11.
    Lisp call: ''prim-def!'' with: 338 with: ''integerDigitSubtractNegative'' with: 0 with: 11.
    Lisp call: ''prim-def!'' with: 339 with: ''integerDigitMultiplyNegative'' with: 0 with: 11.
    Lisp call: ''prim-def!'' with: 340 with: ''integerDigitDivideNegative'' with: 0 with: 11.
    Lisp call: ''prim-def!'' with: 341 with: ''integerDigitCompare'' with: 0 with: 11.
    Lisp call: ''prim-def!'' with: 342 with: ''capabilityAttenuate'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 343 with: ''capabilityRevoke'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 344 with: ''capabilityMask'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 345 with: ''capabilityGrant'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 346 with: ''compiledMethodMarkVatCode'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 347 with: ''compiledMethodIsVatCode'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 348 with: ''capabilityGranted'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 349 with: ''systemDictionaryGcStep'' with: 0 with: 2.
    Lisp call: ''prim-def!'' with: 350 with: ''primitiveInfo'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 351 with: ''portCellDispatch'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 352 with: ''portCellPush'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 353 with: ''portCellPop'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 354 with: ''portCellCurrent'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 355 with: ''compiledMethodSendProfile'' with: 8 with: 4.
    Lisp call: ''prim-def!'' with: 356 with: ''structureMirrorLinkOptimized'' with: 10 with: 4.
    Lisp call: ''prim-def!'' with: 357 with: ''compiledMethodOptimizedVersion'' with: 3 with: 4.
    Lisp call: ''prim-def!'' with: 358 with: ''structureMirrorDeoptimize'' with: 10 with: 4.
    Lisp call: ''prim-def!'' with: 359 with: ''structureMirrorOptimizerControl'' with: 10 with: 4.
    Lisp call: ''prim-def!'' with: 360 with: ''imageInstall'' with: 10 with: 4.
    Lisp call: ''prim-def!'' with: 361 with: ''proxyNew'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 362 with: ''proxyTargetOf'' with: 0 with: 4.
    Lisp call: ''prim-def!'' with: 363 with: ''proxyHandlerOf'' with: 10 with: 4.
    Lisp call: ''prim-def!'' with: 364 with: ''bytesWord64At'' with: 0 with: 2.
    Lisp call: ''prim-def!'' with: 365 with: ''bytesWord64AtPut'' with: 0 with: 2.
    Lisp call: ''prim-fast!'' with: 1.
    Lisp call: ''prim-fast!'' with: 2.
    Lisp call: ''prim-fast!'' with: 3.
    Lisp call: ''prim-fast!'' with: 6.
    Lisp call: ''prim-fast!'' with: 7.
    Lisp call: ''prim-fast!'' with: 8.
    Lisp call: ''prim-fast!'' with: 9.
    Lisp call: ''prim-fast!'' with: 10.
    Lisp call: ''prim-fast!'' with: 11.
    Lisp call: ''prim-fast!'' with: 20.
    Lisp call: ''prim-retire!'' with: 232 with: ''stScannerLispTokens''.
    Lisp call: ''prim-retire!'' with: 236 with: ''stParserLispDumpKindFlags''.
    Lisp call: ''prim-retire!'' with: 239 with: ''stCompilerLispCompileIn''.
    Lisp call: ''prim-retire!'' with: 247 with: ''lispLocalDebuggeeOpenNameHeap''.
    Lisp call: ''prim-retire!'' with: 248 with: ''lispLocalDebuggeeCommandText''.
    Lisp call: ''prim-retire!'' with: 249 with: ''lispLocalDebuggeeClose''.
    Lisp call: ''prim-retire!'' with: 246 with: ''lispEnvironmentCompileNameLine''
  ]
  SysRtInit class >> init22Verify [
    <lisp: ''init@22-verify''>
    Lisp at: ''vf-msg'' put: ''''.
    Lisp at: ''vf-chain'' put: (Lisp call: ''xmalloc'' with: 8 * self vfChainMax)
  ]
  SysRtInit class >> init30Interp [
    <lisp: ''init@30-interp''>
    Lisp at: ''ctx-free'' put: (Lisp call: ''xmalloc'' with: 8 * self ctxFreeMax).
    Memory fill: (Lisp at: ''ctx-free'') words: self ctxFreeMax with: 0.
    Lisp at: ''sp-cache'' put: (Lisp call: ''xmalloc'' with: 64 * self spCacheSize).
    Memory fill: (Lisp at: ''sp-cache'') words: 8 * self spCacheSize with: 0.
    Lisp call: ''op-table-init!''
  ]
  SysRtInit class >> init31Stjit [
    <lisp: ''init@31-stjit''>
    Lisp call: ''stjit-trap-init!''.
    Memory at: (Lisp at: ''op-table'') + (self stjitOp * 8) put: (Lisp addressOf: ''op-h-jit'')
  ]
  SysRtInit class >> init32Optimized [
    <lisp: ''init@32-optimized''>
    Lisp at: ''opt-dead-trap'' put: (Lisp call: ''xmalloc'' with: 65536).
    Memory fill: (Lisp at: ''opt-dead-trap'') words: 8192 with: -144680345676153347.
    Memory at: (Lisp at: ''op-table'') + (self optDeadOp * 8) put: (Lisp addressOf: ''op-h-opt-dead'').
    Lisp at: ''opt-deopt-ctxs'' put: (Lisp call: ''xmalloc'' with: 8 * 64)
  ]
  SysRtInit class >> init47Reflect [
    <lisp: ''init@47-reflect''>
    Lisp at: ''s-changes'' put: (Lisp call: ''intern'' with: ''Changes'').
    Lisp at: ''s-arrow'' put: (Lisp call: ''intern'' with: ''->'')
  ]
  SysRtInit class >> init49Irq [
    <lisp: ''init@49-irq''>
    Lisp call: ''prim-dispatch-init!''
  ]
  SysRtInit class >> init56Lispmirror [
    <lisp: ''init@56-lispmirror''>
    Lisp at: ''lm-type-names'' put: ''i8 u8 i16 u16 i32 u32 i64''.
    Lisp at: ''split-nul-byte'' put: (Lisp call: ''xmalloc'' with: 8).
    Memory fill: (Lisp at: ''split-nul-byte'') words: 1 with: 0.
    Lisp at: ''stat-at'' put: (Lisp call: ''xmalloc'' with: 8 * 10).
    Lisp at: ''stat-len'' put: (Lisp call: ''xmalloc'' with: 8 * 10)
  ]
  SysRtInit class >> init59Step [
    <lisp: ''init@59-step''>
    Lisp at: ''step-trap'' put: (Lisp call: ''xmalloc'' with: 65536).
    Memory fill: (Lisp at: ''step-trap'') words: 8192 with: -72340172838076674.
    Memory at: (Lisp at: ''op-table'') + (self stepOp * 8) put: (Lisp addressOf: ''op-h-step'')
  ]
  SysRtInit class >> init88Image [
    <lisp: ''init@88-image''>
    Lisp at: ''image-root-names'' put: ''st-nil st-true st-false cls-object cls-class cls-metaclass cls-undefined cls-boolean cls-true cls-false cls-smallint cls-float cls-smallfloat cls-boxedfloat cls-lpi cls-lni cls-array cls-string cls-symbol cls-bytearray cls-method cls-context cls-block cls-assoc cls-character cls-process cls-smirror cls-vatsyms cls-vat st-smirror cls-capa cls-pcell st-capa st-chartab st-globals ip-ctx prim-method st-result st-procs st-ready weak-sem low-space-sem step-proc step-ctx step-home step-target step-last step-block step-stop-ctx ip-proc st-irq-rcv st-irq-method st-idle-proc st-inject-method st-input-sem st-sys-early st-dirty prof-objs stjit-profiles opt-entries opt-queue opt-sem opt-map-class cls-proxy proxy-sels''.
    Lisp at: ''image-transient-roots'' put: ''ip-ctx prim-method st-result step-proc step-ctx step-home step-target step-last step-block step-stop-ctx ip-proc st-sys-early st-dirty prof-objs stjit-profiles opt-entries opt-queue opt-map-class proxy-sels''.
    Lisp at: ''image-contract-classes'' put: ''Object Behavior Class Metaclass UndefinedObject Boolean True False Magnitude Number Integer SmallInteger Float SmallFloat64 BoxedFloat64 LargePositiveInteger LargeNegativeInteger Collection SequenceableCollection ArrayedCollection Array String Symbol ByteArray CompiledMethod Context BlockClosure Association Character Process Semaphore Message Screen Rect''.
    Lisp at: ''image-required-roots'' put: ''st-nil st-true st-false cls-object cls-class cls-metaclass cls-undefined cls-boolean cls-true cls-false cls-smallint cls-float cls-smallfloat cls-boxedfloat cls-lpi cls-lni cls-array cls-string cls-symbol cls-bytearray cls-method cls-context cls-block cls-assoc cls-character st-chartab st-globals''
  ]
  SysRtInit class >> primTableSize [ <constant> ^512 ]
  SysRtInit class >> stepOp [ <constant> ^254 ]
  SysRtInit class >> ctxFreeMax [ <constant> ^64 ]
  SysRtInit class >> vfChainMax [ <constant> ^64 ]
  SysRtInit class >> probeCap [ <constant> ^4096 ]
  SysRtInit class >> gcPauseKinds [ <constant> ^7 ]
  SysRtInit class >> spCacheSize [ <constant> ^256 ]
  SysRtInit class >> optDeadOp [ <constant> ^253 ]
  SysRtInit class >> probeWidth [ <constant> ^5 ]
  SysRtInit class >> stjitOp [ <constant> ^255 ]
]' ]
  "globales du runtime avec leur valeur initiale (0 : calculée par la fonction d initialisation de son
   fichier), structures (nom, champs) et fonctions d initialisation dans l ordre : écrites en tête de
   l objet (sysobj 2, étape 10h-5b) ; une ligne par élément"
  SysRuntime class >> globalsSource [ ^'global heap-ptr 0
global mfree-heads 0
global mfree-bytes 0
global cur-region 0
global region-chunk 65536
struct vec data len cap
struct sbuf data len cap
struct htab keys vals cap count mode hashes
global hash-last 0
global symtab 0
global dbg-op-fetch 21
global dbg-op-info 61
global dbg-op-code-read 62
global dbg-op-code-size 63
struct dbg-file name text len
struct dbg-fn name entry end params locals file line end-line inlined folded
struct dbg-global name addr flags
struct dbg-field name offset kind type
struct dbg-struct name size align file line fields
global dbg-ready 0
global dbg-buf 0
global dbg-pos 0
global dbg-files 0
global dbg-fns 0
global dbg-lines 0
global dbg-globals 0
global dbg-structs 0
global dbg-out 0
global dbg-code 0
global dbg-code-cap 0
global dbg-arg 0
global dbg-mnemonics-text 0
global dbg-operand-kinds 0
global dbg-mnemonics 0
global dbg-op-code-append 64
global dbg-op-code-patch 65
global dbg-op-lisp-compile 66
global dbg-op-len 20
global dbg-compile-message 0
global dbg-compiler 0
global dbg-eval-ok 0
struct dbg-trace name source count verbose entry file line
global dbg-traces 0
global dbg-in-trace 0
global dbg-never 0
global fmt-ptr 0
global fmt-bytes 1
global fmt-words 2
global next-oid 1
global float-low-mask 9007199254740991
global om-base 0
global om-free 0
global om-limit 0
global om-other 0
global om-size 0
global om-mark 0
global gc-count 0
global gc-time-total 0
global gc-time-max 0
global gc-time-last 0
global gc-bytes-total 0
global gc-live-last 0
global gc-free 0
global gc-scan 0
global st-roots 0
global st-nil 0
global st-true 0
global st-false 0
global cls-object 0
global cls-class 0
global cls-metaclass 0
global cls-undefined 0
global cls-boolean 0
global cls-true 0
global cls-false 0
global cls-smallint 0
global cls-float 0
global cls-smallfloat 0
global cls-boxedfloat 0
global cls-array 0
global cls-string 0
global cls-symbol 0
global cls-bytearray 0
global cls-method 0
global cls-context 0
global cls-block 0
global cls-assoc 0
global cls-character 0
global st-chartab 0
global st-globals 0
global glob-index 0
global glob-count 0
global st-result 0
global st-compiler 0
global st-procs 0
global ip-proc 0
global meta-watched 64
global st-dirty 0
global st-dirty-count 0
global st-dirty-overflow 0
global st-dirty-raise 0
global db-vector 9
global cls-super 0
global cls-methods 1
global cls-format 2
global cls-fixed 3
global cls-name 4
global cls-this 5
global cls-ivars 6
global cls-cvars 7
global cls-mcount 8
global cls-slots 9
global class-private 0
global sym-table 0
global glob-names 0
global mc-size 2048
global mc-data 0
global mc-epoch 1
global class-gen 0
global om-preset-base 0
global om-preset-other 0
global om-preset-mc 0
global prim-method 0
global gc-moves 0
global meta-replaced 32
global meta-mark 16
global fmt-free 3
global fwd-live 0
global fwd-count 0
global fwd-cycle-base 0
global mn-fix 0
global sth-base 0
global sth-end 0
global sth-max 0
global gc-heap-initial 0
global gc-goal-factor 4
global gc-grows 0
global fl-nbins 40
global fl-bins 0
global fl-total 0
global ol-free 0
global ol-limit 0
global region-min 65536
global gc-reserve 0
global gc-want 0
global gc-stack 0
global nur-lo 0
global nur-hi 0
global eden-base 0
global eden-end 0
global surv-a 0
global surv-b 0
global surv-size 0
global surv-from 0
global surv-free 0
global gc-young-size 0
global young-max 0
global gc-verify 0
global rs-bits 0
global rs-data 0
global rs-cap 0
global rs-len 0
global rs-overflow 0
global ct-base 0
global ct-len 0
global ct-min 256
global gc-phase 0
global gc-marking 0
global sw-pos 0
global sw-run 0
global gc-trigger 0
global gc-mark-budget 20000
global gc-sweep-budget 4194304
global gc-cycles 0
global gc-eager 0
global gc-remark-max 0
global gc-minor-count 0
global gc-minor-total 0
global gc-minor-max 0
global gc-promoted-total 0
global gc-compactions 0
global gc-alloc-acc 0
global mc-young 0
global perm-hi 0
global perm-cards 0
global perm-first 0
global perm-ncards 0
global gc-perm-pos -1
global by-vec 0
global by-n 0
global by-bytes 0
global by-freed 0
global by-threshold 0
global by-kept 0
global ctx-touched 0
global ctx-old 0
global mn-tenure 0
global mn-to 0
global mn-to-free 0
global mn-to-end 0
global mn-promoted 0
global mn-moved 0
global mn-young 0
global mn-from-end 0
global gc-pause-kinds 7
global gc-pause-max 0
global gc-rs-max 0
global gc-pt-minor 0
global gc-pt-remark 0
global gc-pt-full 0
global gc-pt-compact 0
global gc-mark-chunk 4096
global hp-next 0
global gc-sym-pos -1
global gc-freed-cycle 0
global gc-freed-last 0
global low-space-sem 0
global low-space-due 0
global low-space-pct 0
global low-space-level 0
global low-space-signaled 0
global runaway-t0 0
global runaway-w0 0
global runaway-a0 0
global runaway-count 0
global runaway-b0 0
global gc-runaway-fatal 0
global low-space-spare-on 1
global low-space-spare-taken 0
global gc-full-mark-budget 2500
global gc-full-sweep-budget 524288
global gc-full-steps-time 0
global gc-fallback-work 0
global gc-old-alloc 0
global gc-pace-mark 0
global gc-pace-room 1
global gc-marked-cycle 0
global gc-marked-last 0
global weak-cells 0
global weak-free 0
global weak-cleared 0
global weak-signal 0
global weak-sem 0
global cg-gaps 0
global gc-t0 0
global gc-work-total 0
global vat-gcwork 12
global gc-reserve-due 0
global gc-reserve-spent 0
global gc-bounded 0
global gc-ensure-ok 1
global gc-alloc-failed 0
global gc-alloc-retries 0
global gc-alloc-seq 0
global gc-sb 0
global probe-cap 4096
global probe-width 5
global probe-buf 0
global probe-count 0
global inv-no-profiler 1
global inv-no-stepping 1
global op-names 0
global op-kinds 0
global k-none 0
global k-byte 1
global k-pair 2
global k-addr 3
global op-push-self 0
global op-push-nil 1
global op-push-true 2
global op-push-false 3
global op-push-lit 4
global op-push-temp 5
global op-push-ivar 6
global op-push-global 7
global op-push-outer 8
global op-store-temp 9
global op-store-ivar 10
global op-store-global 11
global op-store-outer 12
global op-pop 13
global op-dup 14
global op-send 15
global op-super-send 16
global op-return-top 17
global op-return-self 18
global op-block-return 19
global op-jump 20
global op-jump-false 21
global op-jump-true 22
global op-push-block 23
global op-irq-return 24
global op-discard-return 25
global op-send-arith 26
global op-return-home 27
global op-send-special 28
global op-test-class 29
global op-push-ivar-of 30
global op-store-ivar-of 31
global op-push-context 32
global op-int-arith 33
global op-count 34
global op-first-optimized 29
global arith-ops 0
global special-sels 0
global m-nargs 0
global m-ntemps 1
global m-stack 2
global m-lits 3
global m-code 4
global m-sel 5
global m-owner 6
global m-prim 7
global m-source 8
global m-lines 9
global m-names 10
global m-jit 11
global m-size 12
struct asm nargs ntemps code lits depth maxd lines names
global prim-table-size 512
global prim-names-tab 0
global prim-genres-tab 0
global prim-by-name 0
global prim-group 0
global prim-direct 0
global prim-retired 0
global meta-frozen 8
global vf-msg 0
global vf-cap 0
global vf-depth 0
global vf-start 0
global vf-chain-max 64
global vf-chain 0
global vf-chain-n 0
global cls-process 0
global install-authority 1
global vf-allow-optimized 0
global meta-used 4
global st-smirror 0
global st-smirror-given 0
global cls-smirror 0
global smirror-unsafe-count 0
global cls-vatsyms 0
global cls-vat 0
global rt-stack 0
global rt-out 0
global rt-bound 0
global rt-phase 1
global rt-cur 0
global rt-lref 0
global rt-seen 0
global rt-mask 0
global st-in-vat 0
global vat-deny-counts 0
global vat-deny-logging 0
global st-capa 0
global st-capa-given 0
global cls-capa 0
global capa-kind-never 10
global capa-all-kinds 1022
global meta-vatcode 128
global proc-port 15
global ports-used 0
global pcell-marker 351
global cls-pcell 0
global c-sender 0
global c-pc 1
global c-sp 2
global c-method 3
global c-rcv 4
global c-outer 5
global c-fixed 6
global ip-ctx 0
global ip-pc 0
global ip-sp 0
global ip-code 0
global ip-lits 0
global meta-escaped 128
global ctx-free-max 64
global ctx-free 0
global prim-block-value 100
global quick-self -1
global quick-getter -2
global quick-setter -1000
global quick-const -1000000
global st-abort 0
global repl-mode 0
global run-done 0
global run-result 0
global run-epoch 0
global sp-cache-size 256
global sp-cache 0
global op-table 0
global run-break 0
global op-hooked 0
global stjit-default-threshold 10000
global stjit-threshold 10000
global stjit-op 255
global stjit-trap 0
global stjit-arena 0
global stjit-orig 0
global stjit-arena-mask 1048575
global stjit-sites 0
global stjit-max-bytes 1500
global stjit-compiled 0
global stjit-dump 0
global stjit-emit 1
global stjit-asm-refused 0
global stjit-failures 0
global stjit-buf 0
global stjit-text 0
global stjit-args 0
global stjit-strs 0
global stjit-lits 0
global stjit-depth 0
global stjit-lead 0
global stjit-cap 0
global stjit-bs 0
global stjit-be 0
global stjit-bidx 0
global stjit-rb 0
global stjit-rs 0
global stjit-re 0
global stjit-base 0
global stjit-code 0
global ip-jit 0
global stjit-nest 0
global stjit-hint 1
global stjit-max-nest 100
global stjit-profiling 0
global stjit-profiles 0
global stjit-nprofiles 0
global stjit-prof-index 0
global stjit-site-pcs 0
global stjit-prof-site 6
global sk-mem 0
global sk-self 1
global sk-int 2
global sk-nil 3
global sk-true 4
global sk-false 5
global sk-lit 6
global sk-temp 7
global sk-ivar 8
global sk-global 9
global sk-reg 10
global stjit-nregs 16
global stjit-kind 0
global stjit-arg 0
global stjit-tlocal 0
global stjit-sitex 0
global stjit-tc 0
global stjit-treads 0
global stjit-ai -1
global stjit-bi -1
global stjit-nregions 0
global stjit-structured 0
global stjit-sfail 0
global stjit-rh 0
global stjit-rend 0
global stjit-nloops 0
global stjit-max-structured 800
global stjit-fusedv 0
global opt-entries 0
global opt-nentries 0
global opt-index 0
global opt-live 0
global opt-links-made 0
global opt-links-undone 0
global opt-dead-jit -1
global opt-dead-op 253
global opt-dead-trap 0
global opt-map-class 0
global opt-threshold 0
global opt-countdown 0
global opt-hits 0
global opt-queue 0
global opt-qn 0
global opt-sem 0
global opt-queued 0
global opt-queue-max 64
global opt-deopt-max-frames 64
global opt-deopts 0
global opt-deopt-ctxs 0
global cls-proxy 0
global proxy-target 0
global proxy-handler 1
global proxy-unwrap 2
global proxy-sels 0
global prim-unknown -7777
global tmp-sb 0
global proc-seq 0
global proc-front 0
global default-priority 4
global st-ready 0
global st-ready-n 0
global st-idle-gc-done 0
global st-sys-early 0
global path-buf 0
global path-buf-cap 0
global st-inject-method 0
global st-idle-proc 0
global st-quantum 0
global st-next-deadline 0
global st-tick-period 0
global st-slice-used 0
global st-slice-due 0
global tick-vector 30
global timer-vector 31
global timer-period 100000
global st-input-sem 0
global st-preempt-due 0
global proc-vat 11
global proc-alloc 12
global proc-budget 13
global proc-gcwork 14
global quota-vector 7
global alloc-mark 0
global budgets-on 0
global db-base 0
global db-pos 0
global db-lim 0
global db-bad 0
global db-kind 0
global db-val 0
global db-oid 0
global db-sym 0
global db-out 0
global db-refs 0
global db-refs-cap 0
global db-nrefs 0
global reshape-found 0
global bec-proc 0
global bec-sem 0
global s-changes 0
global s-arrow 0
global atom-ok 0
global int-digits 0
global u8-next 0
global scr-width 0
global scr-height 1
global scr-cells 2
global scr-old 3
global scr-cx 4
global scr-cy 5
global scr-con 6
global scr-last 7
global scr-sb 0
global scr-cont 0
global scr-cur -1
global hl-out 0
global irq-vectors 32
global st-irq-rcv 0
global st-irq-method 0
global st-irq-mask 0
global st-irq-pending 0
global st-irq-key 0
global st-interrupted 0
global st-quit 0
global ctrl-c-key 67108963
global prim-max 512
global prim-groups 0
global fl-ok 1
global fl-two62 0
global fl-buf 0
global cls-lpi 0
global cls-lni 0
global lg-max 32768
global lg-cap 0
global lg-a 0
global lg-b 0
global lg-r 0
global lg-q 0
global lg-qn 0
global lg-rn 0
global lg-pneg 0
global lg-mul-work 30000
global lg-div-work 20000
global lg-print-max 512
global lg-read-max 1200
global st-boot-template 1
global kernel-sources 0
global kernel-recompile 0
global kernel-object-only 0
global kernel-load-rank 0
global lm-sb 0
global lm-type-names 0
global lm-opcode-push 2
global lm-opcode-call 74
global lm-scan-chunk 65536
global split-nul-byte 0
global stat-at 0
global stat-len 0
global opst-on 0
global opst-saved 0
global opst-ops 0
global opst-pairs 0
global opst-prev 0
global opst-total 0
global opst-nsites 65536
global opst-sites 0
global opst-used 0
global opst-lost 0
global opst-arith-fast 0
global opst-ret 0
global opst-ret-base 0
global opst-ret-same 0
global opst-ret-old 0
global opst-ret-keep 0
global prof-on 0
global prof-period 10000
global prof-last 0
global prof-samples 0
global prof-total 0
global prof-nodes 0
global prof-nnodes 0
global prof-max-nodes 200000
global prof-objs 0
global prof-nobjs 0
global prof-index 0
global prof-frames 0
global prof-key-root -9
global prof-key-main -6
global run-level 0
global run-outer 0
global prof-counting 0
global prof-edges 0
global prof-ev 0
global prof-nedges 0
global prof-excl 0
global prof-ovh 0
global prof-emax 0
global prof-last-alloc 0
global prof-total-alloc 0
global prof-gc-total 0
global prof-key-gc-minor -1
global prof-key-gc-full -2
global prof-key-idle -7
global prof-max-depth 5000
global vmw-op-spawn 76
global vmw-op-send 77
global vmw-op-recv 78
global vmw-op-state 79
global vmw-op-kill 80
global vmw-op-len 20
global vmw-op-fetch 21
global vmw-op-budget 81
global vmw-sealed 0
global vmw-num 0
global vmw-child 0
global vmw-out 0
global vmw-booted 0
global vmw-op-watch 82
global vmw-lisp-mark 0
global vmw-lisp-quota 0
global vmw-reply 0
global vmw-op-fresh 83
global wire-buf 0
global wire-sym-b 0
global wd-base 0
global wd-pos 0
global wd-end 0
global wd-count 0
global wd-bytes 0
global wd-ok 1
global fuzz-map 0
global fuzz-prev 0
global fuzz-saved 0
global step-op 254
global step-trap 0
global step-proc 0
global step-mode 0
global step-ctx 0
global step-home 0
global step-line 0
global step-depth 0
global step-floor 0
global step-wait 0
global step-arrive 0
global step-target 0
global step-target-line 0
global step-entered 0
global step-last 0
global step-last-kind 0
global step-block 0
global step-stop-ctx 0
global step-stops 0
global t-ident 1
global t-keyword 2
global t-binary 3
global t-string 5
global t-symbol 6
global t-error 23
global tok-kind 0
global lx-int-max 4611686018427387903
global n-method 14
global n-ivars 15
global n-cvar 16
global load-ok 1
global load-capture 0
global cat-loaded 0
global load-unit 0
global image-contract-version 6
global image-root-names 0
global image-transient-roots 0
global image-contract-classes 0
global image-contract-sb 0
global image-required-roots 0
global image-base 4096
global image-bits 0
global image-bits-n 0
global image-root-sb 0
global boot-op-load 58
global boot-op-save 59
global boot-op-item 60
global boot-op-fetch 21
global vmw-fresh-checked 0
init init@stdlib
init init@debug
init init@15-gc
init init@16-probes
init init@20-bytecode
init init@21-primtable
init init@22-verify
init init@30-interp
init init@31-stjit
init init@32-optimized
init init@47-reflect
init init@49-irq
init init@56-lispmirror
init init@59-step
init init@88-image
' ]
]
"requires: Array Dictionary KernelObject LispEnvironment Object OrderedCollection SortedCollection String SysCompileError SysCompiler
  WriteStream"
