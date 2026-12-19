"Smalltalk système, analyse du dialecte (épique #299, étape 1 ; st/kernel/99-xsystem.st,
 docs/smalltalk-systeme.md) : trois fonctions du runtime traduites à la main (une feuille, la barrière
 d'écriture du GC, le cache des méthodes de l'interpréteur), constructions permises, constructions
 refusées avec leur raison, leur ligne et leur colonne."
TestCase subclass: SysDialectTest [
  "--- les exemples (repris dans docs/smalltalk-systeme.md)"

  "47-unicode.lisp : u8-decode-raw, u8-size, u8-store!"
  SysDialectTest class >> unicodeSource [ ^'SysModule subclass: SysUnicode [
  "u8-next : octet qui suit la dernière séquence décodée"
  Next := 0.
  "u8-decode-raw : point de code de la séquence à l''octet i des n octets à l''adresse p ; une séquence
   invalide rend son premier octet"
  SysUnicode class >> decode: p size: n at: i [
    | b k c j ok d |
    b := Memory u8At: p + i.
    k := b < 128 ifTrue: [0] ifFalse: [b < 194 ifTrue: [-1] ifFalse: [b < 224 ifTrue: [1] ifFalse: [
           b < 240 ifTrue: [2] ifFalse: [b < 245 ifTrue: [3] ifFalse: [-1]]]]].
    Next := i + 1.
    (k <= 0 or: [i + k >= n]) ifTrue: [^b].
    c := b bitAnd: (k = 1 ifTrue: [31] ifFalse: [k = 2 ifTrue: [15] ifFalse: [7]]).
    j := 1. ok := true.
    [ok and: [j <= k]] whileTrue: [
      d := Memory u8At: p + i + j.
      (d >= 128 and: [d < 192]) ifTrue: [c := (c << 6) bitOr: (d bitAnd: 63)] ifFalse: [ok := false].
      j := j + 1].
    (ok and: [(k = 2 and: [c < 2048]) or: [(k = 3 and: [c < 65536])
      or: [(c >= 55296 and: [c < 57344]) or: [c > 1114111]]]]) ifTrue: [ok := false].
    ok ifFalse: [^b].
    Next := i + k + 1.
    ^c
  ]
  "u8-size : longueur UTF-8 d''un point de code valide"
  SysUnicode class >> size: c [
    c < 128 ifTrue: [^1].
    c < 2048 ifTrue: [^2].
    c < 65536 ifTrue: [^3].
    ^4
  ]
  "u8-store! : écrit le point de code c à l''adresse p"
  SysUnicode class >> store: c at: p [
    c < 128 ifTrue: [^Memory u8At: p put: c].
    c < 2048 ifTrue: [
      Memory u8At: p put: (192 bitOr: c >> 6).
      ^Memory u8At: p + 1 put: (128 bitOr: (c bitAnd: 63))].
    c < 65536 ifTrue: [
      Memory u8At: p put: (224 bitOr: c >> 12).
      Memory u8At: p + 1 put: (128 bitOr: (c >> 6 bitAnd: 63)).
      ^Memory u8At: p + 2 put: (128 bitOr: (c bitAnd: 63))].
    Memory u8At: p put: (240 bitOr: c >> 18).
    Memory u8At: p + 1 put: (128 bitOr: (c >> 12 bitAnd: 63)).
    Memory u8At: p + 2 put: (128 bitOr: (c >> 6 bitAnd: 63)).
    ^Memory u8At: p + 3 put: (128 bitOr: (c bitAnd: 63))
  ]
]' ]

  "10-object.lisp et 15-gc.lisp : oop-at-put!, wb-at!, remember-at!, gc-shade! ; les globales
   appartiendront au module du GC, les fonctions pas encore traduites sont appelées dans le Lisp"
  SysDialectTest class >> barrierSource [ ^'SysModule subclass: SysBarrier [
  NurLo := 0. NurHi := 0. SthBase := 0. SthEnd := 0. PermHi := 0. ByN := 0. GcMarking := 0. CtBase := 0.
  "bit 4 de la méta : marqué"
  SysBarrier class >> metaMark [ <constant> ^16 ]
  "oop-at-put! : écrit v dans le champ i de o, avec la barrière"
  SysBarrier class >> store: v in: o at: i [
    <inline>
    | p |
    p := o + 24 + (8 * i).
    Memory at: p put: v.
    self barrier: o slot: p value: v
  ]
  "wb-at! : v vient d''être écrit à l''adresse p de o"
  SysBarrier class >> barrier: o slot: p value: v [
    <barrier>
    (v >= NurLo and: [v < NurHi and: [o < SthEnd and: [o >= SthBase]]]) ifTrue: [self remember: o slot: p].
    (ByN ~= 0 and: [(Lisp call: ''by?'' with: v) ~= 0 and: [o < SthEnd and: [o >= SthBase]]])
      ifTrue: [self remember: o slot: p].
    o < PermHi ifTrue: [Lisp call: ''perm-note!'' with: o with: v].
    GcMarking ~= 0 ifTrue: [Lisp call: ''gc-shade-at!'' with: o with: p with: v]
  ]
  "remember-at! : la carte de la case p, et o dans l''ensemble mémorisé"
  SysBarrier class >> remember: o slot: p [
    Memory u8At: CtBase + (p - SthBase >> 9) put: 1.
    Lisp call: ''rs-add!'' with: o
  ]
  "gc-shade! : grise v pendant le marquage"
  SysBarrier class >> shade: v [
    | m |
    ((Lisp call: ''ptr?'' with: v) ~= 0 and: [v >= PermHi and: [v >= SthBase and: [v < SthEnd]]]) ifTrue: [
      m := Memory at: v + 16.
      (m bitAnd: self metaMark) = 0 ifTrue: [
        Memory at: v + 16 put: (m bitOr: self metaMark).
        Lisp call: ''vec-push!'' with: (Lisp at: ''gc-stack'') with: v]]
  ]
]' ]

  "10-object.lisp et 30-interp.lisp : mc-probe, outer-ctx, fwd-fix-stack!"
  SysDialectTest class >> interpreterSource [ ^'SysModule subclass: SysInterp [
  McData := 0. McSize := 0. McEpoch := 0. IpCtx := 0. IpSp := 0.
  "champ outer d''un contexte"
  SysInterp class >> cOuter [ <constant> ^5 ]
  "oop-at"
  SysInterp class >> field: i of: o [ <inline> ^Memory at: o + 24 + (8 * i) ]
  "mc-probe : méthode du cache global pour (classe, sélecteur), dans l''une des deux voies, ou 0"
  SysInterp class >> probe: cls selector: sel [
    | i e |
    i := (cls bitXor: sel) >> 4 bitAnd: McSize - 1.
    e := McData + (i << 5).
    ((Memory at: e) = cls and: [(Memory at: e + 8) = sel and: [(Memory at: e + 24) = McEpoch]])
      ifTrue: [^Memory at: e + 16].
    e := McData + ((i bitXor: 1) << 5).
    ((Memory at: e) = cls and: [(Memory at: e + 8) = sel and: [(Memory at: e + 24) = McEpoch]])
      ifTrue: [^Memory at: e + 16].
    ^0
  ]
  "outer-ctx : contexte dont d niveaux englobent le contexte actif"
  SysInterp class >> outerContext: d [
    | c n |
    c := IpCtx. n := d.
    [n > 0] whileTrue: [c := self field: self cOuter of: c. n := n - 1].
    ^c
  ]
  "fwd-fix-stack! : receveur et arguments transférés remplacés par leur remplaçant"
  SysInterp class >> fixStack: n [
    1 to: n do: [:k | | v |
      v := self field: IpSp - k of: IpCtx.
      (Lisp call: ''fwd-replaced?'' with: v) ~= 0
        ifTrue: [Lisp call: ''ctx-at-put!'' with: IpCtx with: IpSp - k with: (Lisp call: ''fwd-chase'' with: v)]]
  ]
]' ]

  analyze: aString [ ^SysAnalyzer analyze: aString ]
  "erreur de l'analyse, ou nil"
  errorOf: aString [ ^[SysAnalyzer analyze: aString. nil] on: SysDialectError do: [:e | e return: e] ]
  "une fonction f: x d'un module M dont le corps est donné (ligne 2)"
  inFunction: body [ ^'SysModule subclass: M [
  M class >> f: x [ ' , body , ' ]
  M class >> g: y [ ^y ]
  M class >> k [ <constant> ^7 ]
]' ]

  testUnicodeExample [
    | p m d |
    p := self analyze: self class unicodeSource.
    m := p moduleNamed: #SysUnicode.
    (self expect: m functions keys asSortedCollection asArray) to equal: #(#decode:size:at: #size: #store:at:).
    (self expect: {m globals keys asArray. m globals at: #Next}) to equal: {{#Next}. 0}.
    d := m functionAt: #decode:size:at:.
    (self expect: d argumentNames) to equal: #(#p #n #i).
    (self expect: d temporaryNames) to equal: #(#b #k #c #j #ok #d).
    (self expect: d tree first) to equal: #function
  ]
  testBarrierExample [
    | m |
    m := (self analyze: self class barrierSource) moduleNamed: #SysBarrier.
    (self expect: m functions size) to equal: 5.
    (self expect: m globals size) to equal: 8.
    (self expect: {m constants keys asArray. m constants at: #metaMark}) to equal: {{#metaMark}. 16}.
    (self expect: ((m functionAt: #barrier:slot:value:) hasPragma: #barrier)) to beTrue.
    (self expect: ((m functionAt: #store:in:at:) hasPragma: #inline)) to beTrue
  ]
  testInterpreterExample [
    | m |
    m := (self analyze: self class interpreterSource) moduleNamed: #SysInterp.
    (self expect: m functions size) to equal: 5.
    (self expect: (m functionAt: #fixStack:) temporaryNames) to equal: #(#k #v)
  ]
  "les trois modules ensemble : les noms des uns ne gênent pas les autres"
  testExamplesTogether [
    | p |
    p := self analyze: self class unicodeSource , '
' , self class barrierSource , '
' , self class interpreterSource.
    (self expect: p modules size) to equal: 3.
    (self expect: p functions size) to equal: 13
  ]
  "une constante est remplacée par sa valeur dans l'arbre"
  testConstantFolded [
    | f r |
    f := ((self analyze: (self inFunction: '^self k + M k')) moduleNamed: #M) functionAt: #f:.
    r := ((f tree at: 2) first at: 2).
    (self expect: {r first. (r at: 2). (r at: 3) first. ((r at: 3) at: 2). (r at: 4) first first. ((r at: 4) first at: 2)})
      to equal: #(#send #+ #lit 7 #lit 7)
  ]

  "--- constructions permises"
  acceptedBodies [
    ^#('^x + 1 * 2 - 3 quo: 4' '^x rem: 3' '^(x bitAnd: 255) bitOr: (x bitXor: 1)' '^x << 3 >> 1 >>> 2'
       '^x < 1 or: [x >= 2]' '^(x = 1) not' '^x negated' '^x ~= 0 and: [x == 1 or: [x ~~ 2]]'
       '^x ifTrue: [1] ifFalse: [2]' '^x ifFalse: [1] ifTrue: [2]' 'x ifFalse: [^1]. ^2'
       '[x > 0] whileTrue: [x := x - 1]. ^x' '[x = 0] whileFalse: [x := x - 1]'
       '[x := x - 1. x > 0] whileTrue' '[x := x - 1. x <= 0] whileFalse'
       '| s | s := 0. 1 to: x do: [:i | s := s + i]. ^s' '1 to: x by: -2 do: [:i | M g: i]'
       'x timesRepeat: [M g: 1]'
       '^x caseOf: {[0] -> [1]. [#(1 2 4095)] -> [2]}' '^x caseOf: {[0] -> [1]} otherwise: [3]'
       '^(x + 1) ifOverflow: [0]' '^(x * x) ifOverflow: [^0]' '^(x - 1) ifOverflow: [M g: 0]'
       '^#f:' '| h | h := #g:. ^h value: x' '^''abc''' '^$a' '^true' '^false'
       '^-9223372036854775808' '^9223372036854775807'
       '^Memory u16At: x' 'Memory i32At: x put: -1' '^Memory at: x' 'Memory at: x put: 0'
       '^Memory copyTo: x from: x + 8 count: 16' '^Memory at: x compareAndSwap: 0 with: 1'
       '^Lisp call: ''oop-at'' with: x with: 1' '^Lisp at: ''ip-ctx''' 'Lisp at: ''ip-sp'' put: x'
       'Sys trap: 9' '^Sys op: 13 p1: x l1: 0 p2: 0 l2: 0' '^Sys clock' 'Sys print: x'
       '^Float add: x to: x' '^M g: (self g: x)' '^self f: (M g: x)')
  ]
  testAccepted: body [
    <data: #acceptedBodies>
    (self expect: (self errorOf: (self inFunction: body)) isNil) to beTrue
  ]

  "--- constructions refusées : corps, raison"
  refusedBodies [
    ^#(#('x foo' 'envoi dynamique hors du dialecte : foo')
       #('x printNl; yourself' 'cascade')
       #('^[x]' 'bloc non inliné')
       #('^1.5' 'flottant')
       #('^nil' 'nil n''existe pas')
       #('^super' 'super hors du dialecte')
       #('^thisContext' 'thisContext hors du dialecte')
       #('^y' 'nom inconnu : y')
       #('^x ifTrue: 3' 'ifTrue: demande des blocs')
       #('^x ifTrue: [:a | a]' 'ifTrue: demande des blocs')
       #('x whileTrue: [1]' 'whileTrue: demande un bloc')
       #('1 to: x do: [3]' 'to:do: demande un bloc')
       #('1 to: x by: 0 do: [:i | i]' 'to:by:do: demande')
       #('1 to: x by: x do: [:i | i]' 'to:by:do: demande')
       #('^x caseOf: {[x] -> [1]}' 'caseOf: demande')
       #('^x caseOf: {[4096] -> [1]}' 'caseOf: demande')
       #('^M h' 'fonction inconnue : M h')
       #('^self h: 1' 'fonction inconnue : M h:')
       #('^x // 2' 'quo: et rem:')
       #('^x \\ 2' 'quo: et rem:')
       #('^{x}' 'tableau {')
       #('^M' 'M n''est pas une valeur')
       #('^Memory' 'Memory n''est pas une valeur')
       #('^self' 'self n''est pas une valeur')
       #('Sys trap: x' 'Sys trap: demande un entier')
       #('^Lisp call: x' 'nom littéral')
       #('^Lisp call: #foo' 'nom littéral')
       #('^Memory foo: x' 'Memory ne connaît pas foo:')
       #('^(x foo: 1) ifOverflow: [0]' 'ifOverflow:')
       #('^#(1 2)' 'tableau littéral')
       #('^#h' 'fonction inconnue : #h')
       #('^(M g: x) value' 'envoi dynamique')
       #('^x == 2 ifTrue: [x yourself]' 'envoi dynamique hors du dialecte : yourself')
       #('[:a | a] value: 1' 'bloc non inliné')
       #('^(x + 1.5) ifOverflow: [0]' 'flottant')
       #('^18446744073709551616' 'littéral hors du dialecte')
       #('^x ifTrue: [| x | x]' 'x masque une variable'))
  ]
  testRefused: pair [
    <data: #refusedBodies>
    | e |
    e := self errorOf: (self inFunction: pair first).
    (self expect: e isNil) to beFalse.
    (self expect: (e messageText includesSubstring: (pair at: 2))) to beTrue.
    (self expect: e line) to equal: 2
  ]

  "--- forme des modules"
  refusedModules [
    ^#(#('SysModule subclass: M [ f [ ^1 ] ]' 'méthode de classe')
       #('SysModule subclass: M [ | a | ]' 'pas de variables d''instance')
       #('Object subclass: M [ ]' 'superclasse SysModule ou SysStruct')
       #('M extend [ ]' 'extend hors du dialecte')
       #('Eval [ 1 ]' 'seulement des modules')
       #('SysModule subclass: M [ M class >> f [ <primitive: 1> ^1 ] ]' 'pas de primitive')
       #('SysModule subclass: M [ M class >> f [ <foo> ^1 ] ]' 'pragma inconnu : <foo>')
       #('SysModule subclass: M [ M class >> f [ ^1 ] M class >> f [ ^2 ] ]' 'défini deux fois')
       #('SysModule subclass: M [ ] SysModule subclass: M [ ]' 'défini deux fois')
       #('SysModule subclass: Memory [ ]' 'nom réservé')
       #('SysModule subclass: M [ M class >> k [ <constant> ^1 + 1 ] ]' 'une constante est ^littéral')
       #('SysModule subclass: M [ M class >> k: a [ <constant> ^1 ] ]' 'une constante est ^littéral')
       #('SysModule subclass: M [ A := 1.5. ]' 'valeur initiale d''une globale')
       #('SysModule subclass: M [ A := 1. A := 2. ]' 'défini deux fois')
       #('SysModule subclass: M [ <roots: 3> ]' 'pragma de module')
       #('SysStruct subclass: S [ | a | f [ ^1 ] ]' 'une structure ne déclare que ses champs')
       #('SysModule subclass: M [ M class >> f: M [ ^1 ] ]' 'M est un nom de module'))
  ]
  testRefusedModule: pair [
    <data: #refusedModules>
    | e |
    e := self errorOf: pair first.
    (self expect: e isNil) to beFalse.
    (self expect: (e messageText includesSubstring: (pair at: 2))) to beTrue
  ]
  "racines et transitoires déclarées par des pragmas du corps du module"
  testRootsAndTransients [
    | m |
    m := (self analyze: 'SysModule subclass: M [ <roots: #(#A)> <transients: #(#B)> A := 0. B := 0. ]') moduleNamed: #M.
    (self expect: m roots) to equal: #(#A).
    (self expect: m transients) to equal: #(#B)
  ]

  "--- structures"
  structSource: body [ ^'SysStruct subclass: Asm [ | code len | ]
SysModule subclass: M [ M class >> f: x [ ' , body , ' ] ]' ]
  testStruct [
    | p s |
    p := self analyze: (self structSource: '| a | a := Asm new. Asm code: a put: x. ^(Asm code: a) + (Asm len: a) + Asm size').
    s := p structNamed: #Asm.
    (self expect: s fields) to equal: #(#code #len).
    (self expect: s size) to equal: 16.
    (self expect: (s offsetOf: #len)) to equal: 8
  ]
  testStructUnknownField [
    | e |
    e := self errorOf: (self structSource: '^Asm cap: x').
    (self expect: e messageText) to equal: 'Asm n''a pas de champ pour cap:'
  ]

  "--- <expand> : un nom libre est un local de l'appelant"
  testExpandFreeNames [
    (self expect: (self errorOf: 'SysModule subclass: M [ M class >> step [ <expand> p := p + 1 ] ]') isNil) to beTrue.
    (self expect: (self errorOf: 'SysModule subclass: M [ M class >> step [ p := p + 1 ] ]') messageText) to equal: 'nom inconnu : p'
  ]

  "--- position : la première construction refusée, dans l'ordre du texte"
  testPosition [
    | e |
    e := self errorOf: 'SysModule subclass: M [
  M class >> f: x [
    | a |
    a := x + 1.
    ^a foo + x bar
  ]
]'.
    (self expect: e messageText) to equal: 'envoi dynamique hors du dialecte : foo (appels à un module, opérateurs, value… sur une fonction)'.
    (self expect: e line) to equal: 5.
    (self expect: e column) to equal: 6.
    (self expect: e description) to equal: '5:6: ' , e messageText
  ]
  "une erreur de syntaxe reste une SysDialectError"
  testSyntaxError [
    | e |
    e := self errorOf: 'SysModule subclass: M [ M class >> f [ ^( ] ]'.
    (self expect: (e messageText startsWith: 'syntaxe')) to beTrue
  ]
]
