"Smalltalk système, étape 5 (#305) : modules du runtime migrés du Lisp.

 Chaque module est le source d'un module du Smalltalk système (traduit par SysLispTranslator, relu
 et typé à la main), compilé et activé à la fin du chargement du noyau : ses fonctions Lisp
 deviennent des renvois vers les traductions (SysCompiler >> use:for:). La version Lisp reste celle
 du démarrage du runtime (avant le noyau, rien ne compile le Smalltalk système) et l'oracle des
 tests ; l'amorçage de l'étape 6 la retirera.

 Les accesseurs de la disposition des objets (oop-size, oop-byte-at…) sont recopiés <inline> dans
 un module qui les emploie, sans <lisp:> : le Lisp garde les siens pour ses appelants, le module
 les inline comme le Lisp le faisait."

Object subclass: SysRuntime [
  "noms des modules migrés, dans l'ordre de leur activation"
  SysRuntime class >> moduleNames [ ^#(#SysRtUnicode) ]
  SysRuntime class >> sourceOf: aModuleName [
    aModuleName = #SysRtUnicode ifTrue: [^self unicodeSource].
    ^SysCompileError new signal: 'module du runtime inconnu : ' , aModuleName
  ]
  "un compilateur qui a installé les modules (pour en changer le mode)"
  SysRuntime class >> compiler [
    | c |
    c := SysCompiler new.
    self moduleNames do: [:m | c load: (self sourceOf: m) named: m].
    ^c
  ]
  "compile chaque module et le rend actif"
  SysRuntime class >> install [
    | c |
    c := self compiler.
    self moduleNames do: [:m | c use: #smalltalk for: m].
    ^c
  ]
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
]
"requires: Object SysCompileError SysCompiler"
Eval [ SysRuntime install ]
