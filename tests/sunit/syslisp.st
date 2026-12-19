"Smalltalk système, coexistence avec le Lisp et traduction assistée (épique #299, étape 4 ;
 st/kernel/99-xsystemlisp.st, docs/smalltalk-systeme.md). Un corpus Lisp qui emploie chaque forme
 traduite est défini dans le runtime, traduit, compilé, puis comparé à lui-même par l'oracle ; les
 fonctions de la feuille Unicode du runtime sont traduites et comparées sur toutes leurs entrées ;
 le réglage par module passe le runtime de l'une à l'autre version et revient."
TestCase subclass: SysLispTest [
  SysLispTest class >> defaultTimeoutMs [ ^120000 ]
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
    f := LispEnvironment runtime functionNamed: 'u8-size'.
    r := SysLispTranslator read: f source.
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
    (self expect: (t functionNameOf: 'tl-early')) to equal: 'SysTrText>>tlEarly:'
  ]
  "une globale que le Lisp plie devient une fonction <constant> (même code)"
  testFoldedGlobalBecomesAConstant [
    | t |
    t := SysLispTranslator translateSource: '(define (tl-fold x) (& x (- mc-size 1)))' module: #SysTrFold.
    (self expect: (t source includesSubstring: 'x bitAnd: (self mcSize - 1)')) to beTrue.
    (self expect: (t source includesSubstring: 'mcSize [ <constant> ^2048 ]')) to beTrue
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
  "--- réglage par module"
  testModuleSetting [
    | t c inliner |
    t := SysLispTranslator translateFunctions: #('u8-size' 'cp-valid?') module: #SysTrSwitch.
    c := SysCompiler new.
    c load: t source named: 'tr-switch'.
    (self expect: (c modeOf: #SysTrSwitch)) to equal: #lisp.
    inliner := ((LispEnvironment runtime functionNamed: 'u8-size') inlinedInto select: [:f | f isCurrent]) first name.
    [c use: #smalltalk for: #SysTrSwitch.
     (self expect: (c modeOf: #SysTrSwitch)) to equal: #smalltalk.
     (self expect: ((LispEnvironment runtime functionNamed: 'u8-size') disassembly includesSubstring: 'SysTrSwitch>>u8Size:')) to beTrue.
     "les fonctions qui l'inlinaient sont recompilées : elles appellent la traduction"
     (self expect: ((LispEnvironment runtime functionNamed: inliner) disassembly includesSubstring: 'SysTrSwitch>>u8Size:')) to beTrue.
     (self expect: (self lisp: '(u8-size 70000)')) to equal: 4.
     (self expect: (self lisp: '(cp-valid? 55296)')) to equal: 0.
     "le runtime tourne sur la traduction : les chaînes UTF-8 restent justes"
     (self expect: 'héé' size) to equal: 5.
     (self expect: 'héé' asUppercase) to equal: 'HÉÉ'.
     "le réglage déjà posé ne refait rien"
     c use: #smalltalk for: #SysTrSwitch]
      ensure: [c use: #lisp for: #SysTrSwitch].
    (self expect: (c modeOf: #SysTrSwitch)) to equal: #lisp.
    (self expect: ((LispEnvironment runtime functionNamed: 'u8-size') disassembly includesSubstring: 'SysTrSwitch')) to beFalse.
    (self expect: ((LispEnvironment runtime functionNamed: inliner) disassembly includesSubstring: 'SysTrSwitch')) to beFalse.
    (self expect: (self lisp: '(u8-size 70000)')) to equal: 4.
    (self expect: (c originalSourceOf: 'u8-size')) to equal: (LispEnvironment runtime functionNamed: 'u8-size') source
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
  "--- refus : une forme non traduite est désignée, jamais traduite à moitié"
  testRefusals [
    #(#('(define (tl-r x) (vec-len x))' 'fonction inconnue')
      #('(define (tl-r x) (zork x))' 'fonction inconnue')
      #('(define (tl-r x) (+ (begin (set! x 1) x) 2))' 'ne s''écrit pas ici')
      #('(define (tl-r x) (set! mc-size 3))' 'pliée')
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
