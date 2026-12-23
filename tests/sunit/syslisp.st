"Smalltalk système, traduction assistée du Lisp et modules du runtime (épique #299, étape 4 ;
 st/kernel/99-xsystemlisp.st, docs/smalltalk-systeme.md) : lecture et traduction du Lisp, compilation
 des modules (accesseurs, invariants, inclusion de SysRtBase, refus), codec de la base objet. Les
 comparaisons d'un module à sa source Lisp recompilée à chaud (oracle, coexistence par module) sont
 parties avec la compilation Lisp à chaud (étape 10h-4b-2)."
TestCase subclass: SysLispTest [
  SysLispTest class >> defaultTimeoutMs [ ^120000 ]
  "collecte complète entre deux tests : les compilations des modules (gros arbres, textes) laissent
   des déchets que le marquage incrémental n'a pas encore rendus quand le test suivant de la même part
   demande un grand objet (tas du harnais à son maximum, 64 Mo)"
  tearDown [ Smalltalk gcAtOnce ]
  "--- lecture"
  testReader [
    | r |
    r := SysLispTranslator read: '(define (f x) (+ x 1)) ; commentaire
(g #\a #\( #\newline #\space "a\"b\n" -0x10 +7 foo-bar! ())'.
    (self expect: r size) to equal: 2.
    (self expect: r first) to equal: #(#define #(#f #x) #(#+ #x 1)).
    (self expect: (r at: 2) first) to equal: #g.
    "chaîne non ASCII : relue en UTF-8"
    (self expect: (SysLispTranslator read: '"interprétés 世界"') first) to equal: 'interprétés 世界'.
    (self expect: ((r at: 2) at: 2)) to equal: $a.
    (self expect: ((r at: 2) at: 3)) to equal: $(.
    (self expect: ((r at: 2) at: 4) value) to equal: 10.
    (self expect: ((r at: 2) at: 5) value) to equal: 32.
    (self expect: ((r at: 2) at: 6)) to equal: 'a"b
'.
    (self expect: ((r at: 2) at: 7)) to equal: -16.
    (self expect: ((r at: 2) at: 8)) to equal: 7.
    (self expect: ((r at: 2) at: 9)) to equal: #'foo-bar!'.
    (self expect: ((r at: 2) at: 10)) to equal: #()
  ]
  "le texte d'un fichier entier du runtime se relit"
  testReaderReadsARuntimeFile [
    | f r |
    SysLispTranslator hasRuntimeSources ifFalse: [^self skip: 'runtime lié depuis l''objet seul'].
    r := SysLispTranslator read: (SysLispTranslator lispSourceOf: 'u8-size').
    (self expect: r first first) to equal: #define.
    (self expect: (r first at: 2)) to equal: #(#'u8-size' #c)
  ]
  testIdentifiers [
    (self expect: (SysLispTranslator identifierFor: 'u8-decode-raw')) to equal: 'u8DecodeRaw'.
    (self expect: (SysLispTranslator identifierFor: 'cp-valid?')) to equal: 'isCpValid'.
    (self expect: (SysLispTranslator identifierFor: 'gc-check!')) to equal: 'gcCheck'.
    (self expect: (SysLispTranslator identifierFor: 'int->float')) to equal: 'intToFloat'.
    (self expect: (SysLispTranslator identifierFor: '1+')) to equal: 'n1'
  ]
  "--- traduction"
  testTranslationText [
    | t |
    t := SysLispTranslator translateSource: '(define (tl-sum n) (let ((s 0) (i 1)) (while (<= i n) (set! s (+ s i)) (inc! i)) s))
(define (tl-early x) (if (< x 0) (return 99)) (+ x 1))
(define (tl-param x) (set! x (+ x 1)) (* x x))' module: #SysTrText.
    (self expect: t source) to equal: 'SysModule subclass: SysTrText [
  SysTrText class >> tlSum: n [
    <lisp: ''tl-sum''>
    | s i |
    s := 0.
    i := 1.
    [i <= n] whileTrue: [s := s + i. i := i + 1].
    ^s
  ]
  SysTrText class >> tlEarly: x [
    <lisp: ''tl-early''>
    x < 0 ifTrue: [^99].
    ^x + 1
  ]
  SysTrText class >> tlParam: x [
    <lisp: ''tl-param''>
    | x2 |
    x2 := x.
    x2 := x2 + 1.
    ^x2 * x2
  ]
]
'.
    (self expect: (t selectorOf: 'tl-sum')) to equal: 'tlSum:'.
    (self expect: (t functionNameOf: 'tl-early')) to equal: 'SysTrText>>tlEarly:'.
    "(call f) sans argument : un appel (value), pas l'adresse"
    t := SysLispTranslator translateSource: '(define (tl-ind f) (call f))' module: #SysTrInd.
    (self expect: (t source includesSubstring: 'f value')) to beTrue.
    "(sys op p1 l1 p2 l2) : l'opération en tête, comme le Lisp l'écrit"
    t := SysLispTranslator translateSource: '(define (tl-sys) (sys 74 0 2 0 0))' module: #SysTrSys.
    (self expect: (t source includesSubstring: 'Sys op: 74 p1: 0 l1: 2 p2: 0 l2: 0')) to beTrue.
    "une apostrophe d'une chaîne du Lisp est doublée dans le littéral"
    t := SysLispTranslator translateSource: '(define (tl-q) "l''ancien")' module: #SysTrQuote.
    (self expect: (t source includesSubstring: '^''l''''ancien''')) to beTrue
  ]
  "une globale que le Lisp plie devient une fonction <constant> (même code)"
  testFoldedGlobalBecomesAConstant [
    | t |
    SysLispTranslator hasRuntimeSources ifFalse: [^self skip: 'runtime lié depuis l''objet seul'].
    t := SysLispTranslator translateSource: '(define (tl-fold x) (& x (- fl-nbins 1)))' module: #SysTrFold.
    (self expect: (t source includesSubstring: 'x bitAnd: (self flNbins - 1)')) to beTrue.
    (self expect: (t source includesSubstring: 'flNbins [ <constant> ^40 ]')) to beTrue
  ]
  "le codec de la base objet (module de l'objet de l'amorçage) : mêmes octets que le code Smalltalk de référence de
   89-db.st (slowOnly), même ordre des références, mêmes objets relus"
  testRuntimeDbCodecAgreesWithItsSmalltalk [
    | schema fast slow objs oids refs res values samples dict cyc |
    schema := DbSchema new.
    fast := DbCodec on: schema.
    slow := (DbCodec on: schema) slowOnly: true; yourself.
    objs := OrderedCollection new. oids := IdentityDictionary new.
    refs := [:o | oids at: o ifAbsent: [objs add: o. oids at: o put: objs size]].
    res := [:oid | objs at: oid].
    values := {nil. true. false. 0. 1. 239. 240. 241. 1000000. -1. -240. -1000000. SmallInteger maxVal. SmallInteger maxVal negated - 1.
      (1 bitShift: 60). (1 bitShift: 70). (1 bitShift: 70) negated. $a. (Character value: 255). (Character value: 8364). #sym. #with:with:.
      Dictionary emptyMarker. 'chaîne'. #[1 2 3]. (Array new: 2). Object new. 1.5. -0.0. 1.0e300. (1/3) asFloat}.
    dict := Dictionary new. dict at: #k put: 1; at: 'clé' put: #v; at: 3 put: nil.
    cyc := Array new: 2. cyc at: 1 put: cyc; at: 2 put: values.
    samples := {values. 'texte ordinaire'. String new: 1000 withAll: $z. #[0 255 7]. #sym. dict.
      OrderedCollection new add: 1; add: 'deux'; yourself. Array new: 0. (1 to: 300) asArray. cyc. 3 -> 'quatre'}.
    [samples do: [:o | | seenF seenS e1 e2 bytes d1 d2 |
       seenF := OrderedCollection new. seenS := OrderedCollection new.
       e1 := fast encode: o refs: [:x | seenF add: x. refs value: x].
       e2 := slow encode: o refs: [:x | seenS add: x. refs value: x].
       (self expect: o class -> e1) to equal: o class -> e2.
       (self expect: (seenF size = seenS size and: [(1 to: seenF size) allSatisfy: [:i | (seenF at: i) == (seenS at: i)]])) to beTrue.
       bytes := e2.
       d1 := fast decode: bytes resolve: res.
       d2 := slow decode: bytes resolve: res.
       (self expect: (slow encode: d1 refs: refs)) to equal: (slow encode: d2 refs: refs).
       (self expect: (fast refsIn: bytes) asArray) to equal: (slow refsIn: bytes) asArray].
     "les primitives réussissent (pas de repli silencieux vers le code Smalltalk)"
     samples do: [:o | | info objs2 bytes |
       info := schema infoFor: o class.
       objs2 := fast primRefsOf: o slots: info slots format: info format empty: Dictionary emptyMarker.
       (self expect: o class -> objs2 isNil) to equal: o class -> false.
       bytes := fast primEncode: o id: info id slots: info slots format: info format oids: (objs2 collect: [:x | refs value: x]) empty: Dictionary emptyMarker.
       (self expect: o class -> bytes) to equal: o class -> (slow encode: o refs: refs)]] value
  ]
  "chaque fonction du Lisp est remplacée par un seul module : deux définitions de même nom dans
   l'objet de l'amorçage empêchent le runtime de démarrer (le lien les refuse)"
  testModulesReplaceEachFunctionOnce [
    "(analyse les sources de tous les modules, plus de 120 s virtuelles sous les petits pas du GC)"
    <timeout: 3600000>
    | seen dups |
    seen := Dictionary new. dups := OrderedCollection new.
    SysRuntime moduleNames do: [:m |
      ((StParser parseProgram: (SysRuntime sourceOf: m)) items first methods) do: [:meth |
        (meth pragmas select: [:p | p selector = #lisp:]) do: [:p | | n |
          n := p arguments first.
          (seen includesKey: n) ifTrue: [dups add: n -> {seen at: n. m}] ifFalse: [seen at: n put: m]]]].
    (self expect: seen size) to beAtLeast: 300.
    (self expect: dups asArray) to equal: #()
  ]
  "les fonctions qui plient un invariant du runtime (<invariant:>) sont déclarées : RuntimeInvariant
   >>break: les remet sur leur Lisp d'origine"
  testInvariantDependentsAreDeclared [
    <timeout: 3600000>
    (self expect: SysRuntime computedInvariantDependents) to equal: SysRuntime invariantDependents
  ]
  "en-tête de l'objet (étape 10h-5b) : chaque globale déclarée existe dans le runtime, et celles que le
   Lisp plie (jamais écrites) ont la valeur déclarée ; chaque fonction d'initialisation est dans SysRtInit"
  testRuntimeGlobalsAgreeWithTheLisp [
    | decl env inits wrong src |
    decl := OrderedCollection new. inits := OrderedCollection new.
    SysRuntime globalsSource splitLines do: [:l | | w |
      w := l lines.
      (w notEmpty and: [w first = 'global']) ifTrue: [decl add: (w at: 2) -> (w at: 3) asNumber].
      (w notEmpty and: [w first = 'init']) ifTrue: [inits add: (w at: 2)]].
    (self expect: decl size > 500) to beTrue.
    env := SysEnvironment functions: inits asArray globals: (decl collect: [:a | a key]) asArray.
    wrong := OrderedCollection new.
    decl do: [:a |
      (env addressOf: a key) isNil
        ifTrue: [wrong add: a key , ' absente']
        ifFalse: [| v | v := (Lisp globalNamed: a key) value.
          ((env isFolded: a key) and: [v ~= a value]) ifTrue: [wrong add: a key , ' vaut ' , v printString]]].
    (self expect: wrong asArray) to equal: #().
    src := SysRuntime sourceOf: #SysRtInit.
    (self expect: (inits reject: [:n | src includesSubstring: '<lisp: ''' , n , '''>']) asArray) to equal: #()
  ]
  "accesseurs des structures du Lisp : accès à la mémoire au décalage du champ"
  testStructAccessors [
    | t |
    t := SysLispTranslator translateSource: '(define (tl-r v) (set-vec-len! v (+ (vec-len v) 1)) (vec-data v))' module: #SysTrStruct.
    (self expect: (t source includesSubstring: 'Memory at: v + 8 put: (Memory at: v + 8) + 1')) to beTrue.
    (self expect: (t source includesSubstring: '^Memory at: v')) to beTrue
  ]
  "un invariant du runtime (inv-…) devient une fonction <inline> <invariant:> qui rend 1, pliée tant
   qu'il tient ; la fonction traduite en dépend (étape 10d, #310)"
  testInvariantBecomesAnInvariantFunction [
    | src c |
    src := (SysLispTranslator translateSource: '(define (tl-inv x) (if inv-no-profiler 0 x))' module: #SysTrInv) source.
    (self expect: (src includesSubstring: 'SysTrInv class >> invNoProfiler [ <inline> <invariant: ''inv-no-profiler''> ^Lisp at: ''inv-no-profiler'' ]')) to beTrue.
    c := SysCompiler new.
    c compile: src named: #SysTrInv.
    (self expect: (c invariantDependents at: 'inv-no-profiler') asArray) to equal: #('tl-inv')
  ]
  "un module qui appelle SysRtBase l'inclut : une petite fonction est inlinée, une autre appelée par
   son nom Lisp (servie par l'objet de SysRtBase), jamais recompilée avec lui (étape 10e)"
  testBaseModuleIsIncluded [
    | o |
    o := SysCompiler new objectOf: 'SysModule subclass: SysTrInc [
  SysTrInc class >> first: v [ ^SysRtBase vecGet: v i: 0 ]
  SysTrInc class >> grow: h [ SysRtBase hashGrow: h. ^0 ]
]' named: #SysTrInc.
    (self expect: (o includesSubstring: 'call hash-grow! 1')) to beTrue.
    (self expect: (o includesSubstring: 'vec-get')) to beFalse.
    (self expect: (o includesSubstring: 'SysRtBase>>')) to beFalse.
    (self expect: (o includesSubstring: 'function SysRtBase')) to beFalse
  ]
  "(sizeof s) : la taille de la structure du Lisp, un littéral (prélude, étape 10e)"
  testSizeofIsALiteral [
    | src |
    src := (SysLispTranslator translateSource: '(define (tl-sz) (sizeof vec))' module: #SysTrSz) source.
    (self expect: (src includesSubstring: '^24')) to beTrue.
    (self expect: ([SysLispTranslator translateSource: '(define (tl-sz) (sizeof zork))' module: #SysTrSz. nil]
      on: SysLispError do: [:e | e return: e messageText]) notNil) to beTrue
  ]
  "--- refus : une forme non traduite est désignée, jamais traduite à moitié"
  testRefusals [
    #(#('(define (tl-r x) (vec-zork x))' 'fonction inconnue')
      #('(define (tl-r x) (zork x))' 'fonction inconnue')
      #('(define (tl-r x) (+ (begin (set! x 1) x) 2))' 'ne s''écrit pas ici')
      #('(define (tl-r x) (trap x))' 'entier littéral')
      #('(define (tl-r x) (case x ((y) 1)))' 'clés de case')
      #('(define (tl-r x) (frob))' 'fonction inconnue')
      #('(define (tl-r x) (+ x unknown-name))' 'nom inconnu')
      #('(define (tl-r x) (u8-size x x))' 'prend 1')
      #('(define (tl-r x) (let (x) x))' 'liaison')) do: [:c | | msg |
      msg := [SysLispTranslator translateSource: c first module: #SysTrRefused. nil] on: SysLispError do: [:e | e return: e messageText].
      (self expect: c first -> (msg notNil and: [msg includesSubstring: (c at: 2)])) to equal: c first -> true].
    "une globale pliée par le code Lisp (seulement quand le runtime est lié depuis ses sources)"
    SysLispTranslator hasRuntimeSources ifTrue: [| msg |
      msg := [SysLispTranslator translateSource: '(define (tl-r x) (set! fl-nbins 3))' module: #SysTrRefused. nil]
        on: SysLispError do: [:e | e return: e messageText].
      (self expect: (msg notNil and: [msg includesSubstring: 'pliée'])) to beTrue]
  ]
]
