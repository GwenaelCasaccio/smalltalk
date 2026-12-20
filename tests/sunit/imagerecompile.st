"Méthodes d'une image converties sans l'exécuter (épique #70, étape 5 ; st/kernel/88-imagezrecompile.st) :
 compilation croisée contre les noms de l'image, recompilation qui redonne les mêmes méthodes,
 traduction des bytecodes d'un contrat plus ancien (sans SEND_SPECIAL ni méthodes rapides, opcodes
 renumérotés) et retour. Le système entier : tests/stl/88-imagerecompile.st."
Object subclass: ImgRecPoint [
  | x y |
]

TestCase subclass: ImageRecompileTest [
  | b |
  ImageRecompileTest class >> defaultTimeoutMs [ ^60000 ]
  sources [
    ^#('x ^x' 'y: a y := a' 'sum ^x + y' 'size2 ^x size' 'blocky ^#(1 2) collect: [:e | e + x]'
       'glob ^Point' 'texts ^{''hi''. #sym. $a. 2.5. 100 factorial. #[1 2 3]. #(1 #(2 $b) ''c'')}'
       'nested ^[:a | [:c | a + c + y]] value: 3' 'sup ^super printString' 'nothing ^nil' 'cond: a ^a > 0 ifTrue: [x] ifFalse: [y]'
       'swap | p q | p := 1. q := 2. ^p - q')
  ]
  "image minimale + Point (x y) et ses méthodes, compilées dans l'image depuis leur source"
  setUp [
    | e |
    b := ImageBuilder minimal.
    b defineClass: 'Point' superclass: (b rootNamed: 'cls-object') ivars: #('x' 'y').
    e := ImageEditor on: (self heapOf: b contents).
    self sources do: [:s | e compile: s in: 'Point'].
    e compile: 'origin ^self new' in: 'Point class'.
    b := e imageFile contents
  ]
  stringOf: aByteArray [ | s | s := String new: aByteArray size. s primReplaceFrom: 1 to: s size with: aByteArray startingAt: 1. ^s ]
  "texte du contrat courant, a remplacé par b (une fois)"
  contractReplacing: a with: b [
    | t i |
    t := ImageContract current text.
    i := t indexOfSubstring: a.
    ^(t copyFrom: 1 to: i - 1) , b , (t copyFrom: i + a size to: t size)
  ]
  heapOf: bytes [ ^ImageHeap on: (ImageFile fromBytes: bytes) ]
  editor [ ^ImageEditor on: (self heapOf: b) ]
  result: e [
    | h |
    h := self heapOf: e imageFile contents.
    (self expect: (ImageVerifier on: h) verify) to equal: OrderedCollection new.
    ^h
  ]
  "contrat précédent simulé : sans SEND_SPECIAL (opcodes suivants renumérotés) ni méthodes rapides, sans les racines des
   mandataires (une racine nouvelle du contrat cible s'écrit vide)"
  oldContract [
    | out |
    out := WriteStream on: (String new: 20000).
    ImageContract current text splitLines do: [:l | | w |
      w := l lines.
      ((w size >= 3 and: [(w at: 1) = 'opcode' and: [(w at: 3) = 'SEND_SPECIAL']]) or: [(w notEmpty and: [(w at: 1) = 'quick'])
          or: [w size >= 3 and: [(w at: 1) = 'root' and: [#('cls-proxy' 'proxy-sels') includes: (w at: 3)]]]])
        ifFalse: [
          (w size >= 3 and: [(w at: 1) = 'opcode' and: [(w at: 2) asInteger > 28]])
            ifTrue: [out nextPutAll: 'opcode '; print: (w at: 2) asInteger - 1; nextPutAll: (l copyFrom: 8 + (w at: 2) size to: l size)]
            ifFalse: [
              (w size = 2 and: [(w at: 1) = 'contract'])
                ifTrue: [out nextPutAll: 'contract '; print: ImageContract current version - 1]
                ifFalse: [out nextPutAll: l]].
          out nl]].
    ^ImageContract fromText: out contents
  ]

  testBuiltMethodsAreValid [
    | h c |
    h := self heapOf: b.
    (self expect: (ImageVerifier on: h) verify) to equal: OrderedCollection new.
    c := h classNamed: 'Point'.
    (self expect: c selectors size) to equal: self sources size.
    (self expect: (c methodAt: 'sum') source) to equal: 'sum ^x + y'.
    (self expect: ((c methodAt: 'x') field: 'primitive')) to equal: -2.
    (self expect: ((c methodAt: 'glob') literals first) className) to equal: 'Association'
  ]
  "même code que le compilateur de l'hôte dans une classe de mêmes variables"
  testCrossCompiledCodeIsTheHostCode [
    | h c |
    h := self heapOf: b.
    c := h classNamed: 'Point'.
    #('x ^x' 'y: a y := a' 'sum ^x + y' 'size2 ^x size' 'blocky ^#(1 2) collect: [:e | e + x]' 'cond: a ^a > 0 ifTrue: [x] ifFalse: [y]') do: [:s | | m host |
      host := StCompiler compile: s in: ImgRecPoint install: false.
      m := c methodAt: host selector asString.
      (self expect: m bytecodes) to equal: (self stringOf: host bytecodes).
      (self expect: (m field: 'primitive')) to equal: (host instVarAt: 8)]
  ]
  testUnknownNamesOfTheImage [
    | msg |
    msg := [self editor compile: 'f ^OrderedCollection new' in: 'Point'] on: ImageMigrationError do: [:x | x return: x messageText].
    (self expect: msg) to equal: 'image: Point: undeclared variable OrderedCollection in the image'.
    (self expect: [self editor compile: 'f ^zork' in: 'Point']) to raise: ImageMigrationError.
    (self expect: [self editor compile: 'f ^(' in: 'Point']) to raise: ImageMigrationError
  ]
  "les deux compilateurs : la recompilation par le compilateur de l'hôte redonne les mêmes méthodes"
  testRecompiledMethodsAreTheSame [
    | e c olds h |
    e := self editor.
    c := e classNamed: 'Point'.
    olds := (e methodPairsOf: c) collect: [:p | (e selectorNameOf: (p at: 1)) -> (p at: 2)].
    (self expect: (e recompileClass: 'Point' translator: nil)) to equal: self sources size + 1.
    olds do: [:a | | new |
      new := e methodOf: c named: a key.
      (self expect: new = a value) to equal: false.
      (self expect: (e differenceBetween: a value and: new)) to equal: nil].
    h := self result: e.
    (self expect: ((h classNamed: 'Point') methodAt: 'texts') source) to equal: (self sources at: 7)
  ]
  testDifferencesAreFound [
    | e c a n |
    e := self editor.
    c := e classNamed: 'Point'.
    a := e methodOf: c named: 'sum'.
    e compile: 'sum ^y + x' in: 'Point'.
    n := e methodOf: c named: 'sum'.
    (self expect: (e differenceBetween: a and: n)) to equal: 'bytecodes: bytes of a ByteArray'.
    a := e methodOf: c named: 'texts'.
    e compile: 'texts ^{''hi''. #sym. $a. 2.5. 100 factorial. #[1 2 3]. #(1 #(2 $c) ''c'')}' in: 'Point'.
    (self expect: ((e differenceBetween: a and: (e methodOf: c named: 'texts')) startsWith: 'literals: element ')) to equal: true.
    (self expect: (e differenceBetween: a and: a)) to equal: nil
  ]
  "contrat d'avant et retour : la traduction redonne les mêmes bytecodes et primitives"
  testTranslationToAnOlderContractAndBack [
    | old e h1 h2 sizeOp |
    old := self oldContract.
    e := self editor.
    (self expect: (e translateCodeTo: old)) to beAtLeast: 12.
    h1 := self heapOf: e imageFile contents.
    (self expect: h1 contract version) to equal: ImageContract current version - 1.
    (self expect: h1 contract text = ImageContract current text) to equal: false.
    "send ordinaire (15) au lieu de SEND_SPECIAL ; plus de méthode rapide"
    sizeOp := ((h1 classNamed: 'Point') methodAt: 'size2') bytecodes.
    (self expect: (sizeOp at: 3) value) to equal: 15.
    (self expect: (((h1 classNamed: 'Point') methodAt: 'x') field: 'primitive')) to equal: 0.
    "une image d'un autre contrat ne s'écrit pas sans traduire son code"
    (self expect: [(ImageEditor on: h1) imageFile]) to raise: ImageMigrationError.
    e := ImageEditor on: h1.
    e translateCode.
    h2 := self result: e.
    (self expect: h2 contract text = ImageContract current text) to equal: true.
    "racines absentes du contrat précédent : écrites vides"
    (self expect: (h2 rootNamed: 'proxy-sels')) to equal: 0.
    (self expect: (h2 rootNamed: 'cls-proxy')) to equal: 0.
    (self heapOf: b) classes do: [:c0 | | c2 |
      c2 := h2 classNamed: c0 name.
      c0 selectors do: [:s | | m0 m2 |
        m0 := c0 methodAt: s. m2 := c2 methodAt: s.
        "SEND_SPECIAL (28) revenu en SEND (15), au même endroit"
        (self expect: m2 bytecodes) to equal: (self plainSends: m0 bytecodes).
        (self expect: (m2 field: 'primitive')) to equal: (m0 field: 'primitive')]].
    "la recompilation depuis les sources redonne le code du compilateur"
    e := ImageEditor on: h2.
    e recompileClass: 'Point' translator: nil.
    h2 := self result: e.
    ((self heapOf: b) classNamed: 'Point') selectors do: [:s |
      (self expect: ((h2 classNamed: 'Point') methodAt: s) bytecodes) to equal: (((self heapOf: b) classNamed: 'Point') methodAt: s) bytecodes]
  ]
  plainSends: aString [
    | r k |
    r := aString copy.
    k := 1.
    [k <= r size] whileTrue: [| op |
      op := (r at: k) value.
      op = 28 ifTrue: [r at: k put: (Character value: 15)].
      k := k + 1 + (self operandBytes: op)].
    ^r
  ]
  operandBytes: op [
    | l |
    l := (ImageContract current linesAt: 'opcode') detect: [:x | (x at: 2) asInteger = op].
    ^(l at: 4) asInteger = 3 ifTrue: [2] ifFalse: [(l at: 4) asInteger]
  ]
  "contrat où objectBasicSize porte un autre numéro (500) : renuméroté par son nom ; un opcode qui
   disparaît est refusé"
  testPrimitivesByNameAndMissingOpcodes [
    | e old h text |
    e := self editor.
    e compile: 'bs <primitive: #objectBasicSize> ^0' in: 'Point'.
    h := self heapOf: e imageFile contents.
    (self expect: (((h classNamed: 'Point') methodAt: 'bs') field: 'primitive')) to equal: 22.
    text := self contractReplacing: 'primitive 22 objectBasicSize' with: 'primitive 500 objectBasicSize'.
    old := ImageContract fromText: text.
    e := ImageEditor on: h.
    e translateCodeTo: old.
    h := self heapOf: e imageFile contents.
    (self expect: (((h classNamed: 'Point') methodAt: 'bs') field: 'primitive')) to equal: 500.
    e := ImageEditor on: h.
    e translateCode.
    h := self result: e.
    (self expect: (((h classNamed: 'Point') methodAt: 'bs') field: 'primitive')) to equal: 22.
    "RETURN_TOP absent du contrat d'arrivée"
    old := ImageContract fromText: (self contractReplacing: ' RETURN_TOP ' with: ' RETURN_GONE ').
    (self expect: [self editor translateCodeTo: old]) to raise: ImageMigrationError.
    "primitive inconnue du contrat d'arrivée"
    e := ImageEditor on: (self heapOf: (ImageEditor on: (self heapOf: b)) imageFile contents).
    e compile: 'bs <primitive: #objectBasicSize> ^0' in: 'Point'.
    old := ImageContract fromText: (self contractReplacing: 'primitive 22 objectBasicSize' with: 'primitive 22 objectBasicSizeGone').
    (self expect: [e translateCodeTo: old]) to raise: ImageMigrationError
  ]
  "primitive retirée dans le contrat d'arrivée (retired N nom, épique #299 étape 7f) : le champ
   primitive est remis à 0, la méthode exécute son code de repli ; le contrat courant en a"
  testRetiredPrimitiveFallsBack [
    | e h old |
    (self expect: ((ImageContract current linesAt: 'retired') collect: [:l | l at: 3])) to include: 'stCompilerLispCompileIn'.
    e := self editor.
    e compile: 'bs <primitive: #objectBasicSize> ^0' in: 'Point'.
    old := ImageContract fromText: (self contractReplacing: 'primitive 22 objectBasicSize 0' with: 'retired 22 objectBasicSize').
    e := ImageEditor on: (self heapOf: e imageFile contents).
    e translateCodeTo: old.
    h := self heapOf: e imageFile contents.
    (self expect: (((h classNamed: 'Point') methodAt: 'bs') field: 'primitive')) to equal: 0
  ]
  "une primitive retirée ne change pas la disposition des objets : la chaîne la traduit par les
   noms, sans changelog du noyau (image du corpus de contrat 2 sous le contrat 3)"
  testRetiredPrimitiveKeepsLayout [
    | chain old |
    chain := ImageMigrationChain new.
    old := ImageContract fromText: (self contractReplacing: 'primitive 22 objectBasicSize 0' with: 'retired 22 objectBasicSize').
    (self expect: (chain layoutOf: old)) to equal: (chain layoutOf: ImageContract current)
  ]
  testChangelogInstructions [
    | log e h |
    log := ImageChangelog fromText: 'step 0 1 code
add method Point ''norm ^(x * x) + (y * y)''
recompile method Point>>sum
recompile class Point
translate code'.
    e := self editor.
    log steps first applyTo: e.
    h := self result: e.
    (self expect: ((h classNamed: 'Point') methodAt: 'norm') source) to equal: 'norm ^(x * x) + (y * y)'.
    (self expect: (h image header at: 'schema')) to equal: '1'
  ]

  "--- activations suspendues (étape 6)"
  "contexte de la méthode sel de Point, arrêté au pc donné, temporaires et pile donnés (mots)"
  context: e method: sel pc: pc temps: temps stack: stack [
    | m n words |
    m := e methodOf: (e classNamed: 'Point') named: sel.
    n := (e temporariesOf: m) + (e methodValue: 'stackSize' of: m).
    words := {e nilAddress. e int: pc. e int: 6 + temps size + stack size. m. e nilAddress. e nilAddress} , temps , stack.
    words := words , ((1 to: 6 + n - words size) collect: [:i | e nilAddress]).
    ^e newObject: (e rootNamed: 'cls-context') format: 0 contents: words frozen: false
  ]
  field: aName of: a in: e [ ^e field: (e slot: aName in: 'Context') of: a ]
  testSuspendedContextFollowsTheSameCode [
    | e ctx old new |
    e := self editor.
    ctx := self context: e method: 'cond:' pc: 4 temps: {e int: 5} stack: {e int: 5. e int: 0}.
    old := e methodOf: (e classNamed: 'Point') named: 'cond:'.
    e recompile: 'Point>>cond:'.
    new := e methodOf: (e classNamed: 'Point') named: 'cond:'.
    (self expect: new = old) to equal: false.
    (self expect: (self field: 'method' of: ctx in: e)) to equal: new.
    (self expect: (self field: 'pc' of: ctx in: e)) to equal: (e int: 4).
    (self expect: (e activationsOf: new) size) to equal: 1.
    (self expect: (e activationsOf: old) size) to equal: 0.
    self result: e
  ]
  "code changé : le contexte garde l'ancienne version (hors de la table de la classe), notée au journal"
  testChangedCodeKeepsTheOldVersion [
    | e ctx old h |
    e := self editor.
    ctx := self context: e method: 'cond:' pc: 4 temps: {e int: 5} stack: {e int: 5. e int: 0}.
    old := e methodOf: (e classNamed: 'Point') named: 'cond:'.
    e compile: 'cond: a ^a > 1 ifTrue: [y] ifFalse: [x]' in: 'Point'.
    (self expect: (self field: 'method' of: ctx in: e)) to equal: old.
    (self expect: ((e methodOf: (e classNamed: 'Point') named: 'cond:') = old)) to equal: false.
    h := self result: e.
    (self expect: (((ImageJournal of: h image) linesAt: 'step') includes: 'kept Point>>cond: for 1 activations')) to equal: true
  ]
  "temporaires déclarés dans un autre ordre, puis un de plus : replacés par leur nom, pile décalée"
  testTemporariesFollowTheirNames [
    | e ctx h pc |
    e := self editor.
    "après les deux affectations, avant ^p - q"
    pc := ((e instructionsOf: (e methodOf: (e classNamed: 'Point') named: 'swap')) at: 7) first.
    ctx := self context: e method: 'swap' pc: pc temps: {e int: 1. e int: 2} stack: #().
    e compile: 'swap | q p | p := 1. q := 2. ^p - q' in: 'Point'.
    (self expect: (self field: 'method' of: ctx in: e)) to equal: (e methodOf: (e classNamed: 'Point') named: 'swap').
    (self expect: ((7 to: 8) collect: [:i | e field: i of: ctx])) to equal: {e int: 2. e int: 1}.
    e compile: 'swap | q r p | p := 1. q := 2. ^p - q' in: 'Point'.
    (self expect: ((7 to: 9) collect: [:i | e field: i of: ctx])) to equal: {e int: 2. e nilAddress. e int: 1}.
    (self expect: (self field: 'sp' of: ctx in: e)) to equal: (e int: 9).
    (self expect: (self field: 'pc' of: ctx in: e)) to equal: (e int: pc).
    h := self result: e.
    (self expect: (((ImageJournal of: h image) linesAt: 'step') includes: 'moved 1 activations of Point>>swap')) to equal: true
  ]
  "fermeture d'un bloc et contexte d'un bloc imbriqué : passés aux blocs de la méthode recompilée"
  testClosuresAndBlockContextsFollow [
    | e m blk inner clo ctx new |
    e := self editor.
    m := e methodOf: (e classNamed: 'Point') named: 'nested'.
    blk := (e codeOf: m) at: 2.
    inner := (e codeOf: m) at: 3.
    clo := e newObject: (e rootNamed: 'cls-block') format: 0 contents: {e nilAddress. blk. e nilAddress. e nilAddress} frozen: false.
    ctx := e newObject: (e rootNamed: 'cls-context') format: 0
      contents: ({e nilAddress. e int: 0. e int: 7. inner. e nilAddress. e nilAddress} , ((1 to: 1 + (e methodValue: 'stackSize' of: inner)) collect: [:i | e nilAddress]))
      frozen: false.
    e recompile: 'Point>>nested'.
    new := e codeOf: (e methodOf: (e classNamed: 'Point') named: 'nested').
    (self expect: (e field: 2 of: clo)) to equal: (new at: 2).
    (self expect: (self field: 'method' of: ctx in: e)) to equal: (new at: 3).
    self result: e
  ]
  "un contexte arrêté au milieu d'une instruction : refus"
  testContextInsideAnInstruction [
    | e |
    e := self editor.
    self context: e method: 'cond:' pc: 1 temps: {e int: 5} stack: #().
    (self expect: [e recompile: 'Point>>cond:']) to raise: ImageMigrationError
  ]
]
