"Smalltalk système, coexistence avec le Lisp et traduction assistée (épique #299, étape 4 ;
 st/kernel/99-xsystemlisp.st, docs/smalltalk-systeme.md). Un corpus Lisp qui emploie chaque forme
 traduite est défini dans le runtime, traduit, compilé, puis comparé à lui-même par l'oracle ; les
 fonctions de la feuille Unicode du runtime sont traduites et comparées sur toutes leurs entrées ;
 le réglage par module passe le runtime de l'une à l'autre version et revient."
TestCase subclass: SysLispTest [
  SysLispTest class >> defaultTimeoutMs [ ^120000 ]
  "compilateurs des modules du runtime migrés (étape 5), le temps d'un test : chacun garde ses
   arbres, et le tas du harnais (64 Mo) ne les tient pas d'un test à l'autre (optimiseur au seuil 1)"
  Runtime := nil.
  "collecte complète entre deux tests : les compilations des modules (gros arbres, textes) laissent
   des déchets que le marquage incrémental n'a pas encore rendus quand le test suivant de la même part
   demande un grand objet (tas du harnais à son maximum, 64 Mo)"
  tearDown [ Runtime := nil. Smalltalk gcAtOnce ]
  runtime [
    ^self runtime: SysRuntime moduleNames
  ]
  "un compilateur qui a installé ces modules seulement (chacun se compile en quelques secondes de
   temps virtuel)"
  runtime: names [
    | c |
    Runtime isNil ifTrue: [Runtime := Dictionary new].
    ^Runtime at: names asArray ifAbsentPut: [
      c := SysCompiler new.
      names do: [:m | c load: (SysRuntime sourceOf: m) named: m].
      c]
  ]
  lisp: aString [ ^LispEnvironment runtime evaluate: aString ]
  "instructions de la VM exécutées par 1000 tours de l'expression (Lisp) e"
  count: e setup: s [
    ^self lisp: '(let ((a (xmalloc 8)) (e 0) (i 0) (n0 0) (k 0)) ' , s , ' (set! n0 (sys 74 0 0 0 0)) (while (< k 1000) ' , e , ' (set! k (+ k 1))) (- (sys 74 0 0 0 0) n0))'
  ]
  corpus [ ^'(define tl-g 5)
(define (tl-max a b) (if (> a b) a b))
(define (tl-sign x) (cond ((< x 0) -1) ((= x 0) 0) (else 1)))
(define (tl-and a b) (and a b))
(define (tl-or a b) (or a b (+ a 1)))
(define (tl-sum n) (let ((s 0) (i 1)) (while (<= i n) (set! s (+ s i)) (inc! i)) s))
(define (tl-times n) (let ((s 0)) (dotimes (k n) (set! s (+ s k))) s))
(define (tl-when x) (when (> x 3) (set! tl-g (+ tl-g x)) (* x 2)))
(define (tl-unless x) (unless (> x 3) (dec! x) (- x 1)))
(define (tl-kind c) (case c ((0) 10) ((1 2 3) 20) ((7) 70) (else -1)))
(define (tl-kind2 c) (case c ((0) 10) ((5) 50)))
(define (tl-add a b) (+? a b -1))
(define (tl-mul a b) (*? a b -2))
(define (tl-shadow x) (let ((x (+ x 1))) (let ((x (* x 2)) (y x)) (+ x y))))
(define (tl-param x) (set! x (+ x 1)) (* x x))
(define (tl-early x) (if (< x 0) (return 99)) (+ x 1))
(define (tl-bits a b) (+ (& a b) (| a 1) (^ a b) (<< (& a 7) 2) (>> a 1) (>>> a 60)))
(define (tl-div a b) (if (= b 0) 0 (+ (* (/ a b) 1000) (mod a b))))
(define (tl-mem x) (let ((p (xmalloc 32))) (store p x) (store u8 (+ p 8) x) (aset! u16 p 5 x) (+ (load p) (load u8 (+ p 8)) (aref u16 p 5) (aref p 0))))
(define (tl-not x) (not (!= x 3)))
(define (tl-neg x) (- x))
(define (tl-chr x) (+ x #\a))
(define (tl-call x) (tl-max x (tl-sign x)))
(define (tl-lisp x) (u8-size (& x 1048575)))
(define (tl-global x) (set! tl-g (+ tl-g 1)) (+ tl-g x))
(define (tl-str x) (+ (load u8 "abc") x))
(define (tl-begin x) (if (> x 0) (begin (set! x (+ x 1)) (* x 3)) (- x)))
(define (tl-indirect x) (let ((f tl-neg)) (call f x)))
(define (tl-fold x) (& x (- mc-size 1)))
(define (tl-cond-value x) (let ((k (cond ((< x 10) 1) ((< x 100) 2) (else 3)))) (* k 7)))
' ]
  "noms des fonctions du corpus, et leurs arguments générés par une expression de i"
  corpusCases [
    ^#(#('tl-max' #('(- i 500)' '(- 300 i)')) #('tl-sign' #('(- i 500)')) #('tl-and' #('(& i 1)' '(- i 3)'))
      #('tl-or' #('(& i 1)' '(& i 2)')) #('tl-sum' #('(& i 63)')) #('tl-times' #('(& i 31)')) #('tl-when' #('(- i 500)'))
      #('tl-unless' #('(- i 500)')) #('tl-kind' #('(- i 5)')) #('tl-kind2' #('(- i 5)'))
      #('tl-add' #('(* (- i 1000) 4611686018427387)' '(* (- 1000 i) 4611686018427387)'))
      #('tl-mul' #('(* (- i 1000) 3037000499)' '(- i 999)')) #('tl-shadow' #('(- i 500)')) #('tl-param' #('(- i 500)'))
      #('tl-early' #('(- i 500)')) #('tl-bits' #('(* (- i 1000) 104729)' '(* i 7)')) #('tl-div' #('(* (- i 1000) 97)' '(- (& i 15) 7)'))
      #('tl-mem' #('(* i 65793)')) #('tl-not' #('(- i 5)')) #('tl-neg' #('(- i 500)')) #('tl-chr' #('i')) #('tl-call' #('(- i 500)'))
      #('tl-lisp' #('(* i 1109)')) #('tl-global' #('i')) #('tl-str' #('i')) #('tl-begin' #('(- i 500)'))
      #('tl-indirect' #('(- i 500)')) #('tl-fold' #('(* i 7919)')) #('tl-cond-value' #('(- i 50)')))
  ]
  translateCorpus: aModuleName [
    | t |
    self lisp: self corpus.
    t := SysLispTranslator translateSource: self corpus module: aModuleName.
    SysCompiler new load: t source named: aModuleName.
    ^t
  ]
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
    t := SysLispTranslator translateSource: '(define (tl-fold x) (& x (- fl-nbins 1)))' module: #SysTrFold.
    (self expect: (t source includesSubstring: 'x bitAnd: (self flNbins - 1)')) to beTrue.
    (self expect: (t source includesSubstring: 'flNbins [ <constant> ^40 ]')) to beTrue
  ]
  "chaque forme du corpus, traduite et compilée, donne ce que donne le Lisp"
  testCorpusAgreesWithTheLisp [
    | t |
    t := self translateCorpus: 'SysTrCorpus'.
    self corpusCases do: [:c | | r |
      r := SysLispOracle compare: c first with: (t functionNameOf: c first) count: 2000 arguments: (c at: 2)
        globals: #('tl-g') effect: '0' setup: '(set! tl-g 5)'.
      (self expect: c first -> r) to equal: c first -> nil]
  ]
  "l'oracle voit un écart"
  testOracleSeesADifference [
    self lisp: '(define (tl-o1 x) (+ x 1)) (define (tl-o2 x) (if (= x 37) 0 (+ x 1)))'.
    (self expect: (SysLispOracle compare: 'tl-o1' with: 'tl-o2' count: 100 arguments: #('i'))) to equal: 37.
    self lisp: '(define tl-og 0) (define (tl-o3 x) (set! tl-og x) 0) (define (tl-o4 x) (set! tl-og (if (= x 5) 1 x)) 0)'.
    (self expect: (SysLispOracle compare: 'tl-o3' with: 'tl-o4' count: 100 arguments: #('i') globals: #('tl-og') effect: '0' setup: '0')) to equal: 5
  ]
  "les fonctions de la feuille Unicode du runtime, traduites : mêmes résultats sur toutes les entrées"
  testUnicodeLeafAgreesOnAllInputs [
    | t |
    t := SysLispTranslator translateFunctions: #('u8-size' 'u8-decode-raw' 'u8-store!' 'cp-valid?') module: #SysTrUnicode.
    SysCompiler new load: t source named: 'tr-unicode'.
    self lisp: '(define tl-buf (xmalloc 16))'.
    (self expect: (SysLispOracle compare: 'u8-size' with: 'SysTrUnicode>>u8Size:' count: 1114112 arguments: #('i'))) to beNil.
    (self expect: (SysLispOracle compare: 'cp-valid?' with: 'SysTrUnicode>>isCpValid:' count: 1116112 arguments: #('(- i 1000)'))) to beNil.
    (self expect: (SysLispOracle compare: 'u8-store!' with: 'SysTrUnicode>>u8Store:c:' count: 1114112 arguments: #('tl-buf' 'i')
      globals: #() effect: '(load tl-buf)' setup: '(store tl-buf 0)')) to beNil.
    (self expect: (SysLispOracle compare: 'u8-decode-raw' with: 'SysTrUnicode>>u8DecodeRaw:n:i:' count: 300000
      arguments: #('tl-buf' '(& (>> i 16) 7)' '(& i 3)') globals: #('u8-next') effect: '0' setup: '(store tl-buf (* (& i 65535) 40503))')) to beNil
  ]
  "la traduction mécanique coûte ce que coûte le Lisp (même code ou mieux)"
  testUnicodeLeafInstructionCounts [
    | t |
    t := SysLispTranslator translateFunctions: #('u8-size' 'u8-decode-raw' 'u8-store!') module: #SysTrCount.
    SysCompiler new load: t source named: 'tr-count'.
    #(#('(u8-size (* k 1103))' '(SysTrCount>>u8Size: (* k 1103))' '0')
      #('(u8-store! a (* k 1103))' '(SysTrCount>>u8Store:c: a (* k 1103))' '0')
      #('(u8-decode-raw a 4 (& k 1))' '(SysTrCount>>u8DecodeRaw:n:i: a 4 (& k 1))' '(store a 10461731)')) do: [:c | | l s |
      l := self count: (c at: 1) setup: (c at: 3).
      s := self count: (c at: 2) setup: (c at: 3).
      (self expect: (c at: 2) -> s) to equal: (c at: 2) -> (s min: l)]
  ]
  "--- modules du runtime migrés (étape 5) : actifs dès le chargement du noyau, la version Lisp
   d'origine reste l'oracle"
  "le runtime passe sur les modules migrés, tourne, et revient au Lisp"
  "chaînes et nombres : ce qui passe par les modules"
  workload [
    ^{'héé' size. 'héé' asUppercase. 'ÉCOLE' asLowercase. ('aÉb€c' indexOf: $c). 'a€b' reverse. ('xxÉtéyy' includesSubstring: 'été').
      (2 raisedTo: 200) printString. 100 factorial / 98 factorial. (2 raisedTo: 200) \\ (3 raisedTo: 50). ((2 raisedTo: 300) printString: 16).
      '123456789012345678901234567890' asNumber - 1. (1.5 + 2.25) printString. 3.7 truncated. 0.1 hash. (1/3) asFloat printString. 1.0e300 printString}
  ]
  "construit avec l'objet de l'amorçage, le runtime tourne sur les modules et passe au Lisp d'origine
   ((lisp) NOM) ; tout en Lisp (ST_BOOT_LISP=1), il passe aux modules par des renvois ; puis revient"
  testRuntimeModulesSwitch [
    <timeout: 3600000>
    | c defs before booted other name |
    c := self runtime.
    (self expect: SysRuntime moduleNames) to equal: #(#SysRtUnicode #SysRtNumbers #SysRtDbCodec #SysRtVerify #SysRtPrims #SysRtScreen #SysRtStats #SysRtFuzz #SysRtImage #SysRtKernel #SysRtObject #SysRtReflect #SysRtWorld #SysRtSched #SysRtInterp #SysRtJit #SysRtGc #SysRtMisc #SysRtBase #SysRtAsm).
    booted := SysRuntime isBooted.
    other := booted ifTrue: [#lisp] ifFalse: [#smalltalk].
    SysRuntime moduleNames do: [:m | (self expect: m -> (c modeOf: m)) to equal: m -> (booted ifTrue: [#smalltalk] ifFalse: [#lisp])].
    "une fonction que l'objet remplace (les petites, que le Lisp inline, restent en Lisp)"
    name := booted
      ifTrue: [((c forwardedFunctionsOf: #SysRtUnicode) detect: [:f | (LispEnvironment runtime functionNamed: '(lisp) ' , f lispName) notNil]) lispName]
      ifFalse: ['cp-lower'].
    booted ifTrue: [(self expect: (LispEnvironment runtime functionNamed: name) fileName) to equal: 'boot/SysRtUnicode'].
    defs := (LispEnvironment runtime functions select: [:f | f name = name]) size.
    before := self workload.
    [SysRuntime moduleNames do: [:m | c use: other for: m].
     SysRuntime moduleNames do: [:m | (self expect: m -> (c modeOf: m)) to equal: m -> other].
     booted
       ifTrue: [
         (self expect: (LispEnvironment runtime functionNamed: name) source) to equal: (LispEnvironment runtime functionNamed: '(lisp) ' , name) source.
         (self expect: ((LispEnvironment runtime functionNamed: name) source startsWith: '(define (' , name , ' ')) to beTrue]
       ifFalse: [
         (self expect: (LispEnvironment runtime functionNamed: 'u8-size') source) to equal: '(define (u8-size c) (SysRtUnicode>>u8Size: c))'.
         (self expect: (LispEnvironment runtime functionNamed: 'lg-add!') source) to equal: '(define (lg-add! a na b nb r) (SysRtNumbers>>lgAdd:na:b:nb:r: a na b nb r))'].
     "chaque définition n'est compilée qu'une fois (une unité pour le module)"
     (self expect: ((LispEnvironment runtime functions select: [:f | f name = name]) size)) to equal: defs + 1.
     "mêmes valeurs"
     (self expect: self workload) to equal: before]
      ensure: [SysRuntime moduleNames do: [:m | c use: (booted ifTrue: [#smalltalk] ifFalse: [#lisp]) for: m]].
    SysRuntime moduleNames do: [:m | (self expect: m -> (c modeOf: m)) to equal: m -> (booted ifTrue: [#smalltalk] ifFalse: [#lisp])].
    (self expect: self workload) to equal: before
  ]
  "le codec de la base objet, module actif : mêmes octets que le code Smalltalk de référence de
   89-db.st (slowOnly), même ordre des références, mêmes objets relus"
  testRuntimeDbCodecAgreesWithItsSmalltalk [
    | c schema fast slow objs oids refs res values samples dict cyc |
    c := self runtime: #(#SysRtDbCodec).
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
    self modules: #(#SysRtDbCodec) in: #smalltalk do: [
     samples do: [:o | | seenF seenS e1 e2 bytes d1 d2 |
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
       (self expect: o class -> bytes) to equal: o class -> (slow encode: o refs: refs)]]
  ]
  "installation et vérification des méthodes, changement de forme, refus, ports, vats légers,
   capacités : ce qui passe par le module de 21-26 (suffixe : nom de la classe créée)"
  coreWorkload: suffix [
    | k o r v |
    k := Object subclass: ('SysRtProbe' , suffix) asSymbol.
    k instanceVariableNames: 'a'.
    k compile: 'a ^a'. k compile: 'a: x a := x'.
    o := k new a: 5.
    k instanceVariableNames: 'a b'.
    k compile: 'b ^b'.
    r := OrderedCollection new.
    r add: o a; add: o b; add: k instSize.
    r add: ([k compile: 'p <primitive: #noSuchPrimitive> ^1'. #installed] on: Error do: [:e | e class name]).
    r add: ((Primitive record: [3 + 4. 'abc' size. Smalltalk classGeneration]) collect: [:c | c first]) asArray.
    v := Vat light.
    r add: (v run: [3 + 4]) wait.
    r add: (Fs useCapability: Capability system during: [(v run: [Processor activeProcess environment includesKey: #capability]) wait]).
    v stop.
    ^r asArray
  ]
  testRuntimeCoreAgreesWithTheLisp [
    <timeout: 3600000>
    | r |
    r := self lispAndSmalltalk: #(#SysRtVerify) do: [:mode | self coreWorkload: mode].
    (self expect: r last) to equal: r first
  ]
  "modèle objet (module de 10-object, étape 8) : création des classes, recherche des méthodes par la
   chaîne des superclasses et le cache, super, doesNotUnderstand:, globales, symboles, allocation des
   objets de chaque format, flottants en boîte (suffixe : nom des classes créées)"
  objectWorkload: suffix [
    | a b objs r g sym cn |
    a := Object subclass: ('SysRtObjA' , suffix) asSymbol.
    a instanceVariableNames: 'x'.
    a compile: 'x ^x'. a compile: 'x: v x := v'. a compile: 'who ^#a'. a compile: 'twice ^self who , self who'.
    b := a subclass: ('SysRtObjB' , suffix) asSymbol.
    b compile: 'who ^#b'. b compile: 'up ^super who'.
    "nom d'une classe sans le suffixe"
    cn := [:c | c == a ifTrue: [#A] ifFalse: [c == b ifTrue: [#B] ifFalse: [c name]]].
    r := OrderedCollection new.
    objs := {a new x: 1. b new x: 2. 3. 'abc'. #sym. 4.5. nil. a new}.
    "envois sur des receveurs de classes différentes : cache des méthodes, sites polymorphes"
    1 to: 50 do: [:k | objs do: [:o | r add: (o respondsTo: #who); add: (cn value: o class)]].
    r add: (b new x: 7) x; add: b new who; add: b new up; add: b new twice; add: a new twice.
    r add: ([b new nothingHere] on: MessageNotUnderstood do: [:e | e message selector]).
    r add: (b inheritsFrom: a); add: ((b new) isKindOf: a); add: ((a new) isKindOf: b); add: (cn value: b superclass); add: b class class name.
    r add: (b includesSelector: #who); add: (b includesSelector: #x); add: (b canUnderstand: #x).
    a compile: 'who ^#a2'. r add: a new who; add: b new up.
    "globales et symboles"
    g := ('SysRtObjGlobal' , suffix) asSymbol.
    Smalltalk at: g put: 42. r add: (Smalltalk at: g); add: (Smalltalk includesKey: g).
    Smalltalk removeKey: g. r add: (Smalltalk includesKey: g).
    sym := ('sysRtObjSym' , suffix) asSymbol. r add: sym == ('sysRtObjSym' , suffix) asSymbol; add: sym class name.
    "allocation : pointeurs, octets, mots, caractères, flottants"
    r add: (Array new: 5) size; add: (String new: 3) size; add: (ByteArray new: 9) size; add: (Character value: 200) value;
      add: (Character value: 65) == $A; add: 1.0e300 printString; add: (1.0e300 * 2) class name; add: (2 raisedTo: 70) class name.
    ^r asArray
  ]
  testRuntimeObjectAgreesWithTheLisp [
    <timeout: 3600000>
    | r |
    r := self lispAndSmalltalk: #(#SysRtObject) do: [:mode | self objectWorkload: mode].
    (self expect: r last) to equal: r first
  ]
  "réflexion (module de 47-reflect, étape 8) : changement de forme avec des instances vivantes,
   retrait d'une méthode, become: et becomeForward:, parcours du tas (allInstances), primitives
   atomiques sur des variables d'instance et des cases de pointeurs et de mots (suffixe : noms)"
  reflectWorkload: suffix [
    | k objs r p q arr w |
    k := Object subclass: ('SysRtReflK' , suffix) asSymbol.
    k instanceVariableNames: 'a b'.
    k compile: 'a ^a'. k compile: 'a: x a := x'. k compile: 'b ^b'. k compile: 'gone ^1'.
    objs := (1 to: 20) collect: [:i | k new a: i].
    r := OrderedCollection new.
    k instanceVariableNames: 'z a b c'.
    k compile: 'c ^c'. k compile: 'z ^z'.
    r add: (objs collect: [:o | {o a. o b. o c. o z}]) asArray; add: k instSize.
    r add: (k includesSelector: #gone). k removeSelector: #gone. r add: (k includesSelector: #gone); add: ([objs first gone] on: MessageNotUnderstood do: [:e | #dnu]).
    r add: k allInstances size.
    p := k new a: #p. q := k new a: #q.
    arr := {p. q}.
    p become: q. r add: p a; add: q a; add: (arr first == p); add: (arr collect: [:o | o a]).
    p := k new a: 1. q := 'remplaçant' copy.
    arr := {p. p}. p becomeForward: q.
    r add: (arr first == q); add: (arr last == arr first); add: arr first size.
    w := k new. w instVarAt: 2 put: 10.
    r add: (w instVarAt: 2 fetchAdd: 5); add: (w instVarAt: 2); add: (w instVarAt: 2 swap: #x); add: (w instVarAt: 2);
      add: (w instVarAt: 2 compareAndSwap: #x with: #y); add: (w instVarAt: 2 compareAndSwap: #x with: #z); add: (w instVarAt: 2).
    arr := Array new: 3 withAll: 0.
    r add: (arr basicAt: 2 fetchAdd: 7); add: (arr basicAt: 2 swap: 3); add: (arr basicAt: 2 compareAndSwap: 3 with: 4); add: arr.
    r add: ([#abc basicAt: 1 swap: 3] on: Error do: [:e | e class name]).
    r add: ([w instVarAt: 2 fetchAdd: 1] on: Error do: [:e | e class name]).
    ^r asArray
  ]
  testRuntimeReflectAgreesWithTheLisp [
    <timeout: 3600000>
    | r |
    r := self lispAndSmalltalk: #(#SysRtReflect) do: [:mode | self reflectWorkload: mode].
    (self expect: r last) to equal: r first
  ]
  "mondes et VM enfants (module de 55-world et 58-vmworld, étape 8) : Wire en primitives (mêmes
   octets, même relecture, refus d'un texte forgé), évaluations dans une VM enfant, scellé"
  worldWorkload: suffix [
    | r vals w |
    r := OrderedCollection new.
    vals := {0. -1. SmallInteger maxVal. 2 raisedTo: 80. 1.5. 'héé'. #sym. #(1 $a 'b' #(2 3)). nil. true. ByteArray with: 1 with: 255}.
    vals do: [:v | | s | s := Wire encode: v. r add: s; add: (Wire decode: s)].
    r add: ([Wire decode: 'zzz'] on: Error do: [:e | e class name]).
    r add: ([Wire decode: (Wire encode: #(1 2)) from: 99] on: Error do: [:e | e class name]).
    w := VmWorld new.
    r add: (w evaluate: '3 + 4'); add: (w evaluate: '(1 to: 10) inject: 0 into: [:a :b | a + b]').
    r add: ([w evaluate: '1/0'] on: WorldError do: [:e | #erreur]).
    w sealed: true.
    r add: w isSealed; add: (w evaluate: '#(3 1 2) asSortedCollection asArray').
    r add: ([w evaluate: 'Object subclass: #Evil'] on: WorldError do: [:e | #refus]).
    w kill.
    ^r asArray
  ]
  testRuntimeWorldAgreesWithTheLisp [
    <timeout: 3600000>
    | r |
    r := self lispAndSmalltalk: #(#SysRtWorld) do: [:mode | self worldWorkload: mode].
    (self expect: r last) to equal: r first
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
  "processus et ordonnanceur (module de 46-sched, 49-irq et 59-step, étape 8) : ordre strict des
   priorités, sémaphores, suspension et reprise, fin et ensure, délais virtuels, appel système"
  schedWorkload: suffix [
    | r log sem p q done slice |
    r := OrderedCollection new. log := OrderedCollection new.
    slice := Processor timeSlice. Processor timeSlice: 0.
    [sem := Semaphore new.
     p := [log add: #p1. sem wait. log add: #p2] forkAt: Processor activePriority + 1.
     q := [log add: #q1. sem signal. log add: #q2] forkAt: Processor activePriority - 1.
     log add: #main. Processor yield.
     sem signal. log add: #signaled.
     done := Semaphore new. [log add: #low. done signal] forkAt: Processor activePriority - 1.
     done wait.
     r add: log asArray.
     p := [Semaphore new wait] fork. Processor yield.
     r add: p isSuspended; add: p isTerminated.
     p suspend. r add: p isSuspended. p resume. p terminate. r add: p isTerminated.
     done := Semaphore new.
     p := [[Semaphore new wait] ensure: [log add: #ensured. done signal]] fork. Processor yield.
     p terminate. done wait. r add: log last.
     "chaque délai fini se signale : attendu par un sémaphore, pas par une durée (le rythme
      changeait avec ce qui avait tourné avant, suite coupée en parts : tests/shard-times.txt)"
     done := 0. sem := Semaphore new.
     (1 to: 5) do: [:i | [(Delay forMilliseconds: i) wait. done := done + 1. sem signal] fork].
     5 timesRepeat: [sem wait]. r add: done.
     r add: (Processor activeProcess priority); add: (Semaphore forMutualExclusion critical: [#crit]).
     r add: ((Fs sys: 99999 a: '' b: '') < 0)]
        ensure: [Processor timeSlice: slice].
    ^r asArray
  ]
  testRuntimeSchedAgreesWithTheLisp [
    <timeout: 3600000>
    | r |
    r := self lispAndSmalltalk: #(#SysRtSched) do: [:mode | self schedWorkload: mode].
    (self expect: r last) to equal: r first
  ]
  "interpréteur (30-interp, 32-optimized) : envois, super, doesNotUnderstand:, retours non locaux,
   déroulement, exceptions reprises, primitives qui échouent, récursion profonde, perform:"
  interpWorkload: suffix [
    | r blk deep fib |
    r := OrderedCollection new.
    r add: (3 + 4) ; add: (3 -> 4) value; add: #(3 1 2) asSortedCollection asArray.
    r add: ([:x | x * 2] value: 21); add: (#(1 2 3) inject: 0 into: [:a :b | a + b]).
    r add: (self firstEvenIn: #(1 3 4 5)); add: (self firstEvenIn: #(1 3)).
    blk := [:x | #(1 2 3) detect: [:y | y > x] ifNone: [0]].
    r add: (blk value: 1); add: (blk value: 5).
    r add: ([nil foo] on: MessageNotUnderstood do: [:e | e message selector]).
    r add: ([Error signal: 'x'. 1] on: Error do: [:e | e return: 2]).
    r add: ([(Warning signal: 'w') + 1] on: Warning do: [:e | e resume: 41]).
    r add: ([[1/0] ensure: [r add: #ensured]] on: ZeroDivide do: [:e | #zero]).
    r add: ([[#body] ifCurtailed: [r add: #curtailed]] value).
    r add: (3 perform: #+ with: 4); add: (#(1 2) perform: #size); add: (1000000000 * 1000000000) class name.
    r add: ('abc' at: 2); add: ([#(1 2) at: 5] on: Error do: [:e | #bounds]).
    deep := nil. deep := [:n | n = 0 ifTrue: [0] ifFalse: [1 + (deep value: n - 1)]].
    r add: (deep value: 2000).
    fib := nil. fib := [:n | n < 2 ifTrue: [n] ifFalse: [(fib value: n - 1) + (fib value: n - 2)]].
    r add: (fib value: 18).
    r add: (OrderedCollection new add: 1; add: 2; yourself) asArray; add: thisContext method selector.
    r add: (1 to: 300) asArray hash; add: ((1 to: 50) collect: [:i | i printString size]) asArray.
    ^r asArray
  ]
  firstEvenIn: c [ c do: [:x | x even ifTrue: [^x]]. ^#none ]
  testRuntimeInterpAgreesWithTheLisp [
    <timeout: 3600000>
    | r |
    r := self lispAndSmalltalk: #(#SysRtInterp) do: [:mode | self interpWorkload: mode].
    (self expect: r last) to equal: r first
  ]
  "JIT des méthodes (31-stjit) : méthodes traduites dès le premier appel (seuil 1), envois par le
   cache en ligne, sélecteurs courants, primitives directes, boucles, blocs, retours non locaux,
   récursion ; les mêmes résultats avec le module et avec le Lisp d'origine"
  jitWorkload: suffix [
    | old r |
    old := Lisp evaluate: 'stjit-threshold'.
    Lisp evaluate: '(set! stjit-threshold 1)'.
    ^[r := OrderedCollection new.
      r add: (self firstEvenIn: #(1 3 4 5)); add: (self firstEvenIn: #(1 3)).
      r add: ([nil foo] on: MessageNotUnderstood do: [:e | e message selector]).
      r add: ([[1/0] ensure: [r add: #ensured]] on: ZeroDivide do: [:e | #zero]).
      r add: (3 perform: #+ with: 4); add: ('abc' at: 2); add: (#(3 1 2) asSortedCollection asArray).
      r add: ((1 to: 200) inject: 0 into: [:a :b | a + (b \\ 7)]).
      r add: (((1 to: 50) collect: [:i | i * i]) select: [:x | x even]) size.
      r add: ((1 to: 30) asOrderedCollection removeFirst; removeLast; yourself) size.
      r asArray] ensure: [Lisp evaluate: '(set! stjit-threshold ' , old printString , ')']
  ]
  testRuntimeJitAgreesWithTheLisp [
    <timeout: 3600000>
    | r |
    r := self lispAndSmalltalk: #(#SysRtJit) do: [:mode | self jitWorkload: mode].
    (self expect: r last) to equal: r first
  ]
  "ramasse-miettes (15-gc) : collectes mineures (beaucoup de jeunes), objets qui survivent et
   vieillissent, collectes complètes par étapes et d'un bloc, gros objets, become:, références des
   vieux vers les jeunes (barrière), compactage absent ; mêmes résultats avec le module et le Lisp"
  gcWorkload: suffix [
    | r keep old a b big sum |
    r := OrderedCollection new.
    keep := OrderedCollection new.
    1 to: 3000 do: [:i | | x | x := Array new: 8. x at: 1 put: i. i \\ 10 = 0 ifTrue: [keep add: x]].
    r add: keep size; add: (keep inject: 0 into: [:acc :x | acc + (x at: 1)]).
    old := Array new: 100.
    Smalltalk gcAtOnce.
    1 to: 100 do: [:i | old at: i put: (OrderedCollection with: i with: i printString)].
    Smalltalk gc.
    r add: ((old collect: [:c | c last size]) inject: 0 into: [:x :y | x + y]).
    big := ByteArray new: 200000.
    big at: 199999 put: 7.
    Smalltalk gcAtOnce.
    r add: (big at: 199999).
    a := 'avant' copy. b := 'après' copy.
    a become: b.
    r add: a; add: b.
    sum := 0.
    1 to: 20 do: [:k | sum := sum + (((1 to: 500) collect: [:i | i printString]) inject: 0 into: [:x :s | x + s size])].
    r add: sum.
    ^r asArray
  ]
  testRuntimeGcAgreesWithTheLisp [
    <timeout: 3600000>
    | r |
    r := self lispAndSmalltalk: #(#SysRtGc) do: [:mode | self gcWorkload: mode].
    (self expect: r last) to equal: r first
  ]
  "mandataires (33-proxy : envois interceptés, transmis à la cible, primitives sur le mandataire),
   miroir du Lisp (56-lispmirror : fonctions, globales, structures, pile, mémoire) et journal des
   sondes (16-probes) : mêmes résultats avec le module et le Lisp"
  miscWorkload: suffix [
    | r p q f ev |
    r := OrderedCollection new.
    p := Proxy on: (OrderedCollection with: 3 with: 4).
    p add: 5.
    r add: p size; add: (p inject: 0 into: [:a :b | a + b]); add: (p includes: 4); add: p first.
    q := Proxy on: 'abc'.
    r add: q size; add: (q at: 2); add: q reversed; add: (q , 'de').
    r add: ([Proxy on: nil] on: Error do: [:e | #refus]) class name.
    f := Lisp functionNamed: 'gen-send-to!'.
    r add: f name; add: f params; add: (f source first: 20); add: (f callees collect: [:x | x name]) asSortedCollection asArray.
    r add: ((Lisp functionNamed: 'emit-send!') callers collect: [:x | x name]) asSortedCollection asArray.
    r add: (Lisp globalNamed: 'st-nil') object; add: (Lisp structNamed: 'vec') fieldNames.
    r add: (Lisp read: -8); add: (Lisp functionNamed: 'absente').
    r add: (Lisp functionsInFile: 'st/70-codegen.lisp') size.
    "cache vidé d'abord : sinon l'envoi le trouve rempli par le passage de l'autre version, selon le
     rythme (un faux écart sous la variante GC vérifié)"
    ev := (RuntimeProbe on: #lookupMiss) during: [Lisp evaluate: '(mc-flush!)'. 3 perform: #printString].
    r add: ev isEmpty not.
    ^r asArray
  ]
  testRuntimeMiscAgreesWithTheLisp [
    <timeout: 3600000>
    | r |
    r := self lispAndSmalltalk: #(#SysRtMisc) do: [:mode | self miscWorkload: mode].
    (self expect: r last) to equal: r first
  ]
  "les fonctions qui plient un invariant du runtime (<invariant:>) sont déclarées : RuntimeInvariant
   >>break: les remet sur leur Lisp d'origine"
  testInvariantDependentsAreDeclared [
    <timeout: 3600000>
    (self expect: SysRuntime computedInvariantDependents) to equal: SysRuntime invariantDependents
  ]
  "primitives de base appelées par perform: (les chemins rapides des bytecodes ne passent pas par elles)"
  primsWorkload [
    | r ints |
    r := OrderedCollection new.
    ints := {0. 1. -1. 7. -7. 255. 1000000007. SmallInteger maxVal. SmallInteger minVal. 1 bitShift: 40}.
    #(#+ #- #* #// #\\ #quo: #rem: #bitAnd: #bitOr: #bitXor: #< #> #<= #>= #= #~= #max: #min: #gcd:) do: [:sel |
      ints do: [:a | ints do: [:b |
        r add: ([a perform: sel with: b] on: ZeroDivide do: [:e | #zeroDivide])]]].
    ints do: [:a | r add: (a perform: #bitShift: with: 3); add: (a perform: #bitShift: with: -3); add: (a perform: #negated); add: a printString; add: a hash].
    r add: ('abc' perform: #, with: 'déf'); add: ('abcdef' perform: #copyFrom:to: with: 2 with: 4); add: ('été' perform: #size);
      add: ('abc' perform: #at: with: 2); add: (#(1 $a 'x' #s) perform: #at: with: 3); add: ((Array new: 3) perform: #at:put: with: 2 with: 9);
      add: ('abc' perform: #asSymbol); add: (#abc perform: #size); add: ('abc' perform: #= with: 'abc'); add: ('abc' perform: #hash);
      add: ((1 to: 5) asArray perform: #shallowCopy); add: (Object perform: #name); add: ((Character value: 233) perform: #value);
      add: ([#(1 2) perform: #at: with: 5] on: Error do: [:e | e class name]); add: ('xyz' perform: #reversed).
    ^r asArray
  ]
  testRuntimePrimsAgreeWithTheLisp [
    <timeout: 3600000>
    | c r a b |
    c := self runtime: #(#SysRtPrims).
    #('prim-int' 'floor-div' 'floor-mod' 'int-mul' 'fits-int?') do: [:n | self original: n].
    "entiers autour de 0, des puissances de 2 et des bornes des SmallInteger (63 bits)"
    self lisp: '(define (tl-int k) (let ((m (mod k 16)) (e (mod (>> k 4) 63))) (case m ((0) 0) ((1) 1) ((2) -1) ((3) (<< 1 e)) ((4) (- 0 (<< 1 e))) ((5) (- (<< 1 e) 1)) ((6) 4611686018427387903) ((7) -4611686018427387904) ((8) (- (mod (* k 7919) 2000001) 1000000)) ((9) 9223372036854775807) ((10) (- -9223372036854775807 1)) (else (- (mod (* k 104729) 65537) 32768)))))'.
    a := '(tl-int i)'. b := '(tl-int (>> i 10))'.
    (self expect: (SysLispOracle compare: 'tl-orig-fits-int?' with: 'SysRtPrims>>isFitsInt:' count: 200000 arguments: {a})) to beNil.
    (self expect: (SysLispOracle compare: 'tl-orig-int-mul' with: 'SysRtPrims>>intMul:b:' count: 200000 arguments: {a. b})) to beNil.
    "(division : diviseur non nul ; prim-int n'est appelée que sur des SmallInteger, 62 bits et signe)"
    a := '(>> (tl-int i) 1)'. b := '(let ((d (>> (tl-int (>> i 10)) 1))) (if (= d 0) 3 d))'.
    (self expect: (SysLispOracle compare: 'tl-orig-floor-div' with: 'SysRtPrims>>floorDiv:b:' count: 200000 arguments: {a. b})) to beNil.
    (self expect: (SysLispOracle compare: 'tl-orig-floor-mod' with: 'SysRtPrims>>floorMod:b:' count: 200000 arguments: {a. b})) to beNil.
    b := '(>> (tl-int (>> i 10)) 1)'.
    (self expect: (SysLispOracle compare: 'tl-orig-prim-int' with: 'SysRtPrims>>primInt:a:b:' count: 400000 arguments: {'(+ 1 (mod i 19))'. '(>> (tl-int (>> i 5)) 1)'. '(>> (tl-int (>> i 13)) 1)'})) to beNil.
    r := self lispAndSmalltalk: #(#SysRtPrims) do: [:mode | self primsWorkload].
    (self expect: r last) to equal: r first
  ]
  "écran texte : texte (larges, combinaisons, emoji), remplissage, coloration, colonnes"
  screenWorkload [
    | sc r out |
    sc := Screen width: 30 height: 6.
    r := Rect x: 0 y: 0 width: 30 height: 6.
    sc text: 'héllo 世界 😀 éa' x: 1 y: 0 attr: 3 clip: r max: 28 pad: false.
    sc text: 'ＡＢＣ tab	fin' x: 25 y: 1 attr: 1 clip: r max: 10 pad: true.
    sc fill: (Rect x: 2 y: 2 width: 5 height: 2) code: 42 attr: 5.
    sc text: 'coupé au bord' x: -3 y: 5 attr: 2 clip: r max: 30 pad: false.
    out := OrderedCollection new.
    out addAll: sc lines.
    out add: ((0 to: 29) collect: [:x | (sc charAtX: x y: 0) -> (sc attrAtX: x y: 1)]) asArray.
    #('x := 3 + 4. "commentaire" #sym ''chaîne'' $a' 'foo: bar [ ^self ] 16r1F 2e10' '"ouvert') do: [:line |
      out add: (Highlighter primScan: line state: 0)].
    #('été 世界 😀' 'abc' 'é') do: [:t | out add: ((0 to: t size) collect: [:n | t primColumnsUpTo: n]) asArray.
      out add: ((0 to: 8) collect: [:c | t primByteIndexOfColumn: c]) asArray].
    ^out asArray
  ]
  testRuntimeScreenAgreesWithTheLisp [
    <timeout: 3600000>
    | r |
    r := self lispAndSmalltalk: #(#SysRtScreen #SysRtUnicode) do: [:mode | self screenWorkload].
    (self expect: r last) to equal: r first
  ]
  "aBlock (le mode en argument) avec les modules en Lisp puis en Smalltalk : les deux résultats ;
   les modules reprennent ensuite leur mode d'avant (celui de l'objet de l'amorçage : Smalltalk)"
  lispAndSmalltalk: modules do: aBlock [
    | r |
    r := OrderedCollection new.
    self modules: modules in: #lisp do: [r add: (aBlock value: #lisp)].
    self modules: modules in: #smalltalk do: [r add: (aBlock value: #smalltalk)].
    ^r asArray
  ]
  modules: modules in: mode do: aBlock [
    | c initial |
    c := self runtime: modules.
    initial := modules collect: [:m | c modeOf: m].
    ^[modules do: [:m | c use: mode for: m]. aBlock value]
      ensure: [
        1 to: modules size do: [:k | c use: (initial at: k) for: (modules at: k)].
        "le compilateur d'un test (ses arbres) n'est plus utile : le code des modules est hors du tas ;
         seul celui de tous les modules reste en cache (sinon le tas du harnais déborde)"
        modules asArray = SysRuntime moduleNames ifFalse: [Runtime removeKey: modules asArray ifAbsent: [nil]]]
  ]
  "la source Lisp d'origine, sous le nom tl-orig-NOM"
  original: aName [
    | src head |
    "(la plus ancienne définition : celle du démarrage)"
    src := ((LispEnvironment runtime functionNamed: '(lisp) ' , aName)
      ifNil: [LispEnvironment runtime functions detect: [:f | f name = aName]]) source.
    head := '(define (' , aName , ' '.
    (src startsWith: head) ifFalse: [^self error: aName].
    self lisp: '(define (tl-orig-' , aName , ' ' , (src copyFrom: head size + 1 to: src size)
  ]
  "faux objets d'octets hors du tas (taille dans la méta, octets après) : ASCII, UTF-8 valide et
   invalide, marques de combinaison"
  setUpStrings [
    self runtime: #(#SysRtUnicode).
    #('u8-size' 'u8-store!' 'u8-decode-raw' 'u8-decode' 'cp-valid?' 'cp-lower' 'cp-upper' 'cp-is-upper?' 'cp-is-lower?'
      'cp-letter?' 'cp-width' 'u8-count' 'u8-valid?' 'u8-ascii?' 'u8-byte-index' 'u8-case-into!' 'u8-reverse-into!'
      'ci-find-u' 'u8-width-upto' 'u8-byte-at-column' 'u8-prev-start' 'u8-prev-char' 'u8-next-char') do: [:n | self original: n].
    self lisp: '(define tl-s (xmalloc 96))'.
    self lisp: '(define tl-t (xmalloc 96))'.
    self lisp: '(define tl-d (xmalloc 96))'.
    self lisp: '(define (tl-byte k) (case k ((0) 65) ((1) 97) ((2) 195) ((3) 169) ((4) 226) ((5) 130) ((6) 172) ((7) 240) ((8) 159) ((9) 152) ((10) 128) ((11) 191) ((12) 32) ((13) 204) ((14) 129) ((15) 206) ((16) 145) ((17) 237) ((18) 160) ((19) 244) ((20) 144) (else 227)))'.
    self lisp: '(define (tl-cp k) (case k ((0) 65) ((1) 97) ((2) 233) ((3) 201) ((4) 8364) ((5) 128512) ((6) 769) ((7) 12354) ((8) 945) ((9) 913) ((10) 1040) ((11) 65313) ((12) 32) ((13) 223) ((14) 376) (else 255)))'.
    "des caractères entiers, et parfois un octet seul (suite invalide)"
    self lisp: '(define (tl-fill! b i n) (let ((x (+ i 7)) (j 0) (c 0)) (while (< j n) (set! x (mod (+ (* x 1103) 12345) 1000003)) (set! c (tl-cp (mod (>> x 3) 16))) (if (and (< (mod (>> x 9) 8) 7) (<= (+ j (u8-size c)) n)) (begin (u8-store! (+ (+ b 24) j) c) (set! j (+ j (u8-size c)))) (begin (aset! u8 (+ b 24) j (tl-byte (mod (>> x 3) 22))) (set! j (+ j 1))))) (store (+ b 16) (+ (<< j 8) 1)) 0))'.
    self lisp: '(define (tl-strings! i) (tl-fill! tl-s i (mod i 13)) (tl-fill! tl-t (* i 31) (mod (>> i 4) 4)) (store (+ tl-d 16) (+ (<< (mod i 13) 8) 1)) (store (+ tl-d 24) 0) (store (+ tl-d 32) 0) 0)'
  ]
  testRuntimeUnicodeLeavesAgreeWithTheLisp [
    self setUpStrings.
    #(#('u8-size' 'u8Size:') #('cp-valid?' 'isCpValid:') #('cp-lower' 'cpLower:') #('cp-upper' 'cpUpper:')
      #('cp-is-upper?' 'isCpIsUpper:') #('cp-is-lower?' 'isCpIsLower:') #('cp-letter?' 'isCpLetter:') #('cp-width' 'cpWidth:')) do: [:p |
      (self expect: (p at: 1) -> (SysLispOracle compare: 'tl-orig-' , (p at: 1) with: 'SysRtUnicode>>' , (p at: 2) count: 1116112 arguments: #('(- i 1000)')))
        to equal: (p at: 1) -> nil].
    (self expect: (SysLispOracle compare: 'tl-orig-u8-store!' with: 'SysRtUnicode>>u8Store:c:' count: 1114112 arguments: #('tl-d' 'i')
      globals: #() effect: '(load tl-d)' setup: '(store tl-d 0)')) to beNil.
    (self expect: (SysLispOracle compare: 'tl-orig-u8-decode-raw' with: 'SysRtUnicode>>u8DecodeRaw:n:i:' count: 300000
      arguments: #('tl-d' '(& (>> i 16) 7)' '(& i 3)') globals: #('u8-next') effect: '0' setup: '(store tl-d (* (& i 65535) 40503))')) to beNil
  ]
  testRuntimeUnicodeStringsAgreeWithTheLisp [
    | cases |
    self setUpStrings.
    cases := #(
      #('u8-decode' 'u8Decode:i:' #('tl-s' '(mod (>> i 3) 13)') #('u8-next') '0')
      #('u8-count' 'u8Count:' #('tl-s') #() '0')
      #('u8-valid?' 'isU8Valid:' #('tl-s') #() '0')
      #('u8-ascii?' 'isU8Ascii:' #('tl-s') #() '0')
      #('u8-byte-index' 'u8ByteIndex:k:' #('tl-s' '(mod (>> i 2) 9)') #() '0')
      #('u8-width-upto' 'u8WidthUpto:n:' #('tl-s' '(mod (>> i 2) 15)') #() '0')
      #('u8-byte-at-column' 'u8ByteAtColumn:col:' #('tl-s' '(mod (>> i 2) 9)') #() '0')
      #('u8-prev-start' 'u8PrevStart:i:' #('tl-s' '(mod (>> i 5) 13)') #() '0')
      #('u8-prev-char' 'u8PrevChar:i:' #('tl-s' '(mod (>> i 5) 13)') #() '0')
      #('u8-next-char' 'u8NextChar:i:' #('tl-s' '(mod (>> i 5) 13)') #() '0')
      #('ci-find-u' 'ciFindU:b:' #('tl-s' 'tl-t') #() '0')
      #('u8-case-into!' 'u8CaseInto:d:k:' #('tl-s' 'tl-d' '(& i 1)') #('u8-next') '(^ (load (+ tl-d 24)) (* 3 (load (+ tl-d 32))))')
      #('u8-reverse-into!' 'u8ReverseInto:d:' #('tl-s' 'tl-d') #('u8-next') '(^ (load (+ tl-d 24)) (* 3 (load (+ tl-d 32))))')).
    cases do: [:c |
      (self expect: (c at: 1) -> (SysLispOracle compare: 'tl-orig-' , (c at: 1) with: 'SysRtUnicode>>' , (c at: 2) count: 200000
          arguments: (c at: 3) globals: (c at: 4) effect: (c at: 5) setup: '(tl-strings! i)'))
        to equal: (c at: 1) -> nil]
  ]
  "magnitudes aléatoires (octets, poids fort non nul, quatre octets nuls après) et empreinte d'un tampon"
  setUpNumbers [
    self runtime: #(#SysRtNumbers).
    #('lg-add!' 'lg-sub!' 'lg-cmp' 'lg-mul!' 'lg-divmod!' 'lg-trim' 'lg-small?' 'lg-small-val' 'fl-hash' 'fl-int-ok?' 'lg-mul-cost'
      'lg-div-too-long?' 'lg-chunk-digits' 'lg-pow') do: [:n | self original: n].
    self lisp: '(lg-ensure! 256)'.
    self lisp: '(define tl-na (xmalloc 64))'.
    self lisp: '(define tl-nb (xmalloc 64))'.
    self lisp: '(define tl-nr (xmalloc 128))'.
    self lisp: '(define (tl-mag! b i n) (let ((x (+ i 11)) (j 0)) (while (< j (+ n 4)) (set! x (mod (+ (* x 1103) 12345) 1000003)) (aset! u8 b j (if (< j n) (& (>> x 4) 255) 0)) (set! j (+ j 1))) (if (> n 0) (aset! u8 b (- n 1) (+ 1 (& x 127)))) 0))'.
    self lisp: '(define (tl-nums! i) (tl-mag! tl-na i (+ 1 (mod i 24))) (tl-mag! tl-nb (* i 7) (+ 1 (mod (>> i 5) 20))) (let ((k 0)) (while (< k 16) (store (+ tl-nr (* 8 k)) 0) (set! k (+ k 1)))) 0)'.
    self lisp: '(define (tl-mix p n) (let ((x 0) (k 0)) (while (< k n) (set! x (^ (* 31 (& x 4294967295)) (load (+ p (* 8 k))))) (set! k (+ k 1))) x))'
  ]
  testRuntimeNumbersAgreeWithTheLisp [
    <timeout: 3600000>
    | na nb cases |
    self setUpNumbers.
    na := '(+ 1 (mod i 24))'. nb := '(+ 1 (mod (>> i 5) 20))'.
    cases := {
      {'lg-add!'. 'lgAdd:na:b:nb:r:'. {'tl-na'. na. 'tl-nb'. nb. 'tl-nr'}. #(). '(tl-mix tl-nr 8)'}.
      {'lg-sub!'. 'lgSub:na:b:nb:r:'. {'tl-na'. na. 'tl-nb'. nb. 'tl-nr'}. #(). '(tl-mix tl-nr 8)'}.
      {'lg-cmp'. 'lgCmp:na:b:nb:'. {'tl-na'. na. 'tl-nb'. nb}. #(). '0'}.
      {'lg-mul!'. 'lgMul:na:b:nb:r:'. {'tl-na'. na. 'tl-nb'. nb. 'tl-nr'}. #(). '(tl-mix tl-nr 12)'}.
      {'lg-divmod!'. 'lgDivmod:na:b:nb:'. {'tl-na'. na. 'tl-nb'. nb}. #('lg-qn' 'lg-rn'). '(^ (tl-mix lg-q 4) (* 3 (& (tl-mix lg-r 4) 65535)))'}.
      {'lg-trim'. 'lgTrim:n:'. {'tl-na'. '(mod i 30)'}. #(). '0'}.
      {'lg-small?'. 'isLgSmall:n:neg:'. {'tl-na'. '(mod i 10)'. '(& i 1)'}. #(). '0'}.
      {'lg-small-val'. 'lgSmallVal:n:neg:'. {'tl-na'. '(mod i 8)'. '(& i 1)'}. #(). '0'}.
      {'fl-hash'. 'flHash:'. {'(^ (<< i 46) (* i 2654435761))'}. #(). '0'}.
      {'fl-int-ok?'. 'isFlIntOk:'. {'(^ (<< i 46) (* i 2654435761))'}. #(). '0'}.
      {'lg-mul-cost'. 'lgMulCost:nb:'. {na. nb}. #(). '0'}.
      {'lg-div-too-long?'. 'isLgDivTooLong:nb:'. {'(mod i 40000)'. '(mod (>> i 3) 30000)'}. #(). '0'}.
      {'lg-chunk-digits'. 'lgChunkDigits:'. {'(+ 2 (mod i 35))'}. #(). '0'}}.
    cases do: [:c |
      (self expect: (c at: 1) -> (SysLispOracle compare: 'tl-orig-' , (c at: 1) with: 'SysRtNumbers>>' , (c at: 2) count: 100000
          arguments: (c at: 3) globals: (c at: 4) effect: (c at: 5) setup: '(tl-nums! i)'))
        to equal: (c at: 1) -> nil]
  ]
  "--- réglage par module"
  "une fonction restée en Lisp (op-has-literal?, inlinée par le désassembleur des méthodes)"
  testModuleSetting [
    | t c inliner expected values |
    t := SysLispTranslator translateFunctions: #('op-has-literal?') module: #SysTrSwitch.
    c := SysCompiler new.
    c load: t source named: 'tr-switch'.
    (self expect: (c modeOf: #SysTrSwitch)) to equal: #lisp.
    inliner := ((LispEnvironment runtime functionNamed: 'op-has-literal?') inlinedInto select: [:f | f isCurrent]) first name.
    values := [(0 to: 40) collect: [:op | self lisp: '(op-has-literal? ' , op printString , ')']].
    expected := values value.
    (self expect: (expected includes: 1)) to beTrue.
    [c use: #smalltalk for: #SysTrSwitch.
     (self expect: (c modeOf: #SysTrSwitch)) to equal: #smalltalk.
     (self expect: ((LispEnvironment runtime functionNamed: 'op-has-literal?') disassembly includesSubstring: 'SysTrSwitch>>isOpHasLiteral:')) to beTrue.
     "les fonctions qui l'inlinaient sont recompilées : elles appellent la traduction"
     (self expect: ((LispEnvironment runtime functionNamed: inliner) disassembly includesSubstring: 'SysTrSwitch>>isOpHasLiteral:')) to beTrue.
     (self expect: values value) to equal: expected.
     "le désassembleur des méthodes tourne sur la traduction"
     (self expect: ((Object >> #printString) printString) notEmpty) to beTrue.
     "le réglage déjà posé ne refait rien"
     c use: #smalltalk for: #SysTrSwitch]
      ensure: [c use: #lisp for: #SysTrSwitch].
    (self expect: (c modeOf: #SysTrSwitch)) to equal: #lisp.
    (self expect: ((LispEnvironment runtime functionNamed: 'op-has-literal?') disassembly includesSubstring: 'SysTrSwitch')) to beFalse.
    (self expect: ((LispEnvironment runtime functionNamed: inliner) disassembly includesSubstring: 'SysTrSwitch')) to beFalse.
    (self expect: values value) to equal: expected.
    (self expect: (c originalSourceOf: 'op-has-literal?')) to equal: (LispEnvironment runtime functionNamed: 'op-has-literal?') source
  ]
  testModuleSettingErrors [
    | c |
    c := SysCompiler new.
    (self expect: [c use: #smalltalk for: #SysAbsent]) to raise: SysCompileError.
    c load: 'SysModule subclass: SysTrBad [ SysTrBad class >> f: x [ <lisp: ''u8-size''> ^x ] SysTrBad class >> g [ <lisp: ''u8-size''> ^1 ] ]' named: 'tr-bad'.
    (self expect: [c use: #fast for: #SysTrBad]) to raise: SysCompileError.
    "g n'a pas le nombre d'arguments de u8-size, et deux fonctions remplacent u8-size : rien ne change"
    (self expect: [c use: #smalltalk for: #SysTrBad]) to raise: SysCompileError.
    (self expect: (c modeOf: #SysTrBad)) to equal: #lisp.
    (self expect: (self lisp: '(u8-size 70000)')) to equal: 4.
    c load: 'SysModule subclass: SysTrBad2 [ SysTrBad2 class >> f: x [ <lisp: ''u8-size''> ^x ] SysTrBad2 class >> g: x [ <lisp: ''u8-size''> ^x ] ]' named: 'tr-bad2'.
    (self expect: [c use: #smalltalk for: #SysTrBad2]) to raise: SysCompileError.
    (self expect: (self lisp: '(u8-size 70000)')) to equal: 4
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
    (self expect: (src includesSubstring: 'SysTrInv class >> invNoProfiler [ <inline> <invariant: ''inv-no-profiler''> ^1 ]')) to beTrue.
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
      #('(define (tl-r x) (set! fl-nbins 3))' 'pliée')
      #('(define (tl-r x) (trap x))' 'entier littéral')
      #('(define (tl-r x) (case x ((y) 1)))' 'clés de case')
      #('(define (tl-r x) (frob))' 'fonction inconnue')
      #('(define (tl-r x) (+ x unknown-name))' 'nom inconnu')
      #('(define (tl-r x) (u8-size x x))' 'prend 1')
      #('(define (tl-r x) (let (x) x))' 'liaison')) do: [:c | | msg |
      msg := [SysLispTranslator translateSource: c first module: #SysTrRefused. nil] on: SysLispError do: [:e | e return: e messageText].
      (self expect: c first -> (msg notNil and: [msg includesSubstring: (c at: 2)])) to equal: c first -> true]
  ]
]
