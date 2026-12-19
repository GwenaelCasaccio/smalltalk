"Smalltalk système, étape 5 (#305) : modules du runtime migrés du Lisp.

 Chaque module est le source d'un module du Smalltalk système (traduit par SysLispTranslator, relu
 et typé à la main). SysRuntime compiler le compile et l'installe ; SysRuntime install le rend
 actif aussi : ses fonctions Lisp deviennent des renvois vers les traductions (SysCompiler >>
 use:for:), et use: #lisp for: défait le réglage.

 Rien n'est activé au chargement du noyau : une redéfinition à chaud garde l'ancien code, et les
 fonctions qui inlinaient un module sont recompilées en entier (47-unicode et les nombres :
 80 fonctions, 39 528 instructions mortes, 91 000 de plus au total, 2 Mo de plus dans chaque
 instantané). L'amorçage de l'étape 6 compilera les modules à la construction, sans double, et
 retirera la version Lisp ; d'ici là, les tests (tests/sunit/syslisp.st) compilent les modules,
 les comparent à la source Lisp d'origine (oracle) et font tourner le runtime sur eux.

 Les accesseurs de la disposition des objets (oop-size, oop-byte-at…) sont recopiés dans un
 module qui les emploie, sans <lisp:> : le Lisp garde les siens pour ses appelants, le module les
 inline comme le Lisp le faisait."

Object subclass: SysRuntime [
  "noms des modules migrés, dans l'ordre de leur activation"
  SysRuntime class >> moduleNames [ ^#(#SysRtUnicode #SysRtNumbers #SysRtDbCodec) ]
  SysRuntime class >> sourceOf: aModuleName [
    aModuleName = #SysRtUnicode ifTrue: [^self unicodeSource].
    aModuleName = #SysRtNumbers ifTrue: [^self numbersSource].
    aModuleName = #SysRtDbCodec ifTrue: [^self dbcodecSource].
    ^SysCompileError new signal: 'module du runtime inconnu : ' , aModuleName
  ]
  "un compilateur qui a installé les modules (pour en changer le mode)"
  SysRuntime class >> compiler [
    | c |
    c := SysCompiler new.
    self moduleNames do: [:m | c load: (self sourceOf: m) named: m].
    ^c
  ]
  "compile chaque module et le rend actif (rend le compilateur : c use: #lisp for: m le défait)"
  SysRuntime class >> install [
    | c |
    c := self compiler.
    self moduleNames do: [:m | c use: #smalltalk for: m].
    ^c
  ]
  "50-float.lisp et 51-largeint.lisp : flottants (primitives du groupe 11), grands entiers ; lg-prim!
   reste en Lisp (il passe 5 arguments, Lisp call: en prend 4)"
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
    (Lisp at: ''fl-buf'') = 0 ifTrue: [Lisp at: ''fl-buf'' put: (Lisp call: ''xmalloc'' with: 48)].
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
    n caseOf: {[#(320 321 322 323 324 325 326 327 328 329)] -> [r := self arg: argc i: 0. a := self arg: argc i: 1. (self isFloatValue: r) not ifTrue: [^0]. x := self floatBits: r. y := self numBits: a. (Lisp at: ''fl-ok'') not ifTrue: [^0]. n = 320 ifTrue: [^self primReturn: argc v: (self stFloat: (Float add: x to: y))]. n = 321 ifTrue: [^self primReturn: argc v: (self stFloat: (Float subtract: y from: x))]. n = 322 ifTrue: [^self primReturn: argc v: (self stFloat: (Float multiply: x by: y))]. n = 323 ifTrue: [^self primReturn: argc v: (self stFloat: (Float divide: x by: y))]. n = 324 ifTrue: [^self primReturn: argc v: (self stBool: (Float less: x than: y))]. n = 325 ifTrue: [^self primReturn: argc v: (self stBool: (Float less: y than: x))]. n = 326 ifTrue: [^self primReturn: argc v: (self stBool: (Float lessOrEqual: x than: y))]. n = 327 ifTrue: [^self primReturn: argc v: (self stBool: (Float lessOrEqual: y than: x))]. n = 328 ifTrue: [^self primReturn: argc v: (self stBool: (Float equal: x to: y))]. ^self primReturn: argc v: (self stBool: (Float equal: x to: y) not)]. [330] -> [r2 := self arg: argc i: 0. ((self isFloatValue: r2) and: [self isFlIntOk: (self floatBits: r2)]) ifTrue: [^self primReturn: argc v: (self stInt: (Float truncated: (self floatBits: r2)))]. ^0]. [331] -> [r3 := self arg: argc i: 0. (self isInt: r3) ifTrue: [^self primReturn: argc v: (self stFloat: (Float fromInteger: (self intVal: r3)))]. ^0]. [332] -> [r4 := self arg: argc i: 0. (self isFloatValue: r4) ifTrue: [k := self flText: (self floatBits: r4). Lisp call: ''gc-ensure!'' with: 32 + k. s := Lisp call: ''oop-alloc'' with: (Lisp at: ''cls-string'') with: self fmtBytes with: k. Lisp call: ''memcpy'' with: s + 24 with: (Lisp at: ''fl-buf'') + 8 with: k. ^self primReturn: argc v: s]. ^0]. [333] -> [r5 := self arg: argc i: 0. k2 := self arg: argc i: 1. ((self isFloatValue: r5) and: [(self isInt: k2) and: [((self intVal: k2) >= 0) and: [(self intVal: k2) <= 13]]]) ifTrue: [^self primReturn: argc v: (self stFloat: (Float math: (self intVal: k2) of: (self floatBits: r5)))]. ^0]. [334] -> [s2 := self arg: argc i: 1. (self isBytesObj: s2) ifTrue: [w := Float read: s2 + 24 count: (self oopSize: s2). ^self primReturn: argc v: (w = -1 ifTrue: [(Lisp at: ''st-nil'')] ifFalse: [self stFloat: w])]. ^0]. [335] -> [r6 := self arg: argc i: 0. k3 := self arg: argc i: 1. a2 := self arg: argc i: 2. ((self isFloatValue: r6) and: [(self isInt: k3) and: [((self intVal: k3) >= 0) and: [(self intVal: k3) <= 2]]]) ifTrue: [x2 := self floatBits: r6. y2 := self numBits: a2. (Lisp at: ''fl-ok'') ifTrue: [^self primReturn: argc v: (self stFloat: (Float binary: (self intVal: k3) of: x2 and: y2))]. ^0]. ^0]. [336] -> [r7 := self arg: argc i: 0. (self isFloatValue: r7) ifTrue: [h := self flHash: (self floatBits: r7). h ifTrue: [^self primReturn: argc v: h]. ^0]. ^0]. [#(337 338 339 340 341)] -> [^Lisp call: ''lg-prim!'' with: n with: argc]} otherwise: [^(Lisp at: ''prim-unknown'')]
  ]
  SysRtNumbers class >> lgEnsure: n [
    <lisp: ''lg-ensure!''>
    | c |
    (n + 16) > (Lisp at: ''lg-cap'') ifTrue: [c := self max: 2 * (Lisp at: ''lg-cap'') b: n + 1024. Lisp at: ''lg-a'' put: (Lisp call: ''xmalloc'' with: c + 16). Lisp at: ''lg-b'' put: (Lisp call: ''xmalloc'' with: c + 16). Lisp at: ''lg-q'' put: (Lisp call: ''xmalloc'' with: c + 16). Lisp at: ''lg-r'' put: (Lisp call: ''xmalloc'' with: (2 * c) + 16). Lisp at: ''lg-cap'' put: c. ^0].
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
    Lisp call: ''memcpy'' with: o + 24 with: buf with: m.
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
    [ok and: [i < len]] whileTrue: [d := Lisp call: ''digit-value'' with: (Memory u8At: s + i). d >= base ifTrue: [ok := 0] ifFalse: [acc := (acc * base) + d. k := k + 1. k = c ifTrue: [n := self lgMulAdd: (Lisp at: ''lg-a'') n: n m: (self lgPow: base c: c) d: acc. acc := 0. k := 0]]. i := i + 1].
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
    self lgEnsure: 8 * ((Lisp call: ''strlen'' with: text) + 2).
    n := self lgParse: text len: (Lisp call: ''strlen'' with: text) base: base.
    neg := (Lisp at: ''lg-pneg'').
    k := self lgDigits: n base: 10.
    neg ifTrue: [Lisp call: ''sb-putc!'' with: sb with: 45].
    [k > 0] whileTrue: [k := k - 1. Lisp call: ''sb-putc!'' with: sb with: (Memory u8At: (Lisp at: ''lg-r'') + k)]
  ]
  SysRtNumbers class >> lgLiteral: text base: base [
    <lisp: ''lg-literal''>
    <returns: ''Oop''>
    | n |
    n := self lgParse: text len: (Lisp call: ''strlen'' with: text) base: base.
    ^self lgMake: (Lisp at: ''lg-a'') n: n neg: (Lisp at: ''lg-pneg'')
  ]
  SysRtNumbers class >> lgLiteralRoom: text [
    <lisp: ''lg-literal-room''>
    ^self lgRoom: (Lisp call: ''strlen'' with: text)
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
  "47-dbcodec.lisp : primitives du codec de la base objet (17 fonctions sur 18 ; db-encode! reste en Lisp : accesseurs de la structure sbuf)"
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
    (Lisp at: ''db-sym'') = 0 ifTrue: [Lisp at: ''db-sym'' put: (Lisp call: ''sb-new'')].
    Lisp call: ''sb-reset!'' with: (Lisp at: ''db-sym'').
    Lisp call: ''sb-putn!'' with: (Lisp at: ''db-sym'') with: (Lisp at: ''db-base'') + (Lisp at: ''db-pos'') with: n.
    Lisp at: ''db-pos'' put: (Lisp at: ''db-pos'') + n.
    ^Lisp call: ''st-symbol'' with: (Lisp call: ''sb-str'' with: (Lisp at: ''db-sym''))
  ]
  SysRtDbCodec class >> dbNoteRef: slot oid: oid [
    <lisp: ''db-note-ref!''>
    | cap n |
    ((Lisp at: ''db-nrefs'') + 2) >= (Lisp at: ''db-refs-cap'') ifTrue: [cap := (Lisp at: ''db-refs-cap'') = 0 ifTrue: [64] ifFalse: [2 * (Lisp at: ''db-refs-cap'')]. n := Lisp call: ''xmalloc'' with: 8 * cap. (Lisp at: ''db-refs'') ifTrue: [Lisp call: ''memcpy'' with: n with: (Lisp at: ''db-refs'') with: 8 * (Lisp at: ''db-nrefs'')]. Lisp at: ''db-refs'' put: n. Lisp at: ''db-refs-cap'' put: cap].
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
    ^Lisp call: ''sb-putc!'' with: (Lisp at: ''db-out'') with: b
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
    ^Lisp call: ''sb-putn!'' with: (Lisp at: ''db-out'') with: o + 24 with: (self oopSize: o)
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
    (Lisp call: ''float-value?'' with: v) ifTrue: [k := Lisp call: ''fl-text!'' with: (Lisp call: ''float-bits'' with: v). self dbOutByte: 11. self dbOutVarint: k. ^Lisp call: ''sb-putn!'' with: (Lisp at: ''db-out'') with: (Lisp at: ''fl-buf'') + 8 with: k].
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
]' ]
]
"requires: Object SysCompileError SysCompiler"
