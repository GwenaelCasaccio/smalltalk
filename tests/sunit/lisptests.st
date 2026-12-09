"Tests Lisp lancés depuis Smalltalk (plan des tests Lisp, étape 5) : chaque test dans une VM
 imbriquée, issue d'après son rapport (passé, vérification en échec avec l'endroit, erreur de la VM,
 ignoré), suite d'un fichier, nom des tests, session de débogage du test."
TestCase subclass: LispTestsTest [
  LispTestsTest class >> defaultTimeoutMs [ ^120000 ]
  nl [ ^String with: (Character value: 10) ]
  demo [
    ^'(define (sq x) (* x x))', self nl,
     '(define (test-passes) (expect-eq (sq 3) 9))', self nl,
     '(define (test-fails)', self nl,
     '  (expect-eq (sq 2) 5))', self nl,
     '(define (boom n) (/ n 0))', self nl,
     '(define (test-crashes)', self nl,
     '  (boom 1))', self nl,
     '(define (test-skipped) (test-skip "plus tard"))', self nl,
     '(define (test-setup) 0)', self nl,
     '(define (helper a) a)', self nl
  ]
  outcomeOf: aName in: aResult [ ^aResult outcomes detect: [:o | o selector == aName asSymbol] ]

  testNamesFollowTheRunnerRules [
    (self expect: (LispTestRunner testNamesIn: self demo)) to equal: #('test-passes' 'test-fails' 'test-crashes' 'test-skipped').
    (self expect: (LispTestRunner testNamesIn: '(define (test-args x) 1)', self nl, ' (define (test-indented) 1)')) to equal: #()
  ]
  testEachOutcomeComesFromTheReport [
    | r o |
    r := Lisp runTests: self demo named: 'demo.lisp'.
    (self expect: r outcomes size) to equal: 4.
    (self expect: (self outcomeOf: 'test-passes' in: r) status) to equal: #passed.
    o := self outcomeOf: 'test-fails' in: r.
    (self expect: o status) to equal: #failed.
    (self expect: o location) to equal: 'demo.lisp:4'.
    (self expect: o details) to equal: #('demo.lisp:4: (expect-eq (sq 2) 5))' '  got 4, expected 5').
    (self expect: o testName) to equal: 'demo.lisp>>test-fails'.
    o := self outcomeOf: 'test-crashes' in: r.
    (self expect: o status) to equal: #error.
    (self expect: o message) to equal: 'division by zero'.
    (self expect: o location) to equal: 'demo.lisp:5'.
    (self expect: (o details includes: '  #1 test-crashes+1 (demo.lisp:7)')) to beTrue.
    o := self outcomeOf: 'test-skipped' in: r.
    (self expect: o status) to equal: #skipped.
    (self expect: o message) to equal: 'plus tard'
  ]
  testACompileErrorIsAnError [
    | r |
    r := Lisp runTests: '(define (test-x) (expect-eq (nope) 1))' named: 'bad.lisp'.
    (self expect: r outcomes first status) to equal: #error.
    (self expect: (r outcomes first message includesSubstring: 'nope')) to beTrue
  ]
  testAFileIsASuite [
    | s |
    Fs write: 'lisptests-demo.lisp' with: self demo.
    s := Lisp testSuiteFor: 'lisptests-demo.lisp'.
    (self expect: s size) to equal: 4.
    (self expect: (s tests collect: [:t | t testName]) first) to equal: 'lisptests-demo.lisp>>test-passes'.
    (self expect: (Lisp runTests: 'lisptests-demo.lisp') summary) to equal: (TestRunner run: s) summary
  ]
  testDebuggingStopsAtTheErrorOfTheTest [
    | t d |
    t := (LispTestRunner new suiteForSource: self demo named: 'demo.lisp') tests detect: [:x | x lispName = 'test-crashes'].
    d := LispLocalDebuggee open: self demo named: t debugName.
    [d continue.
     (self expect: d isError) to beTrue.
     (self expect: d functionName) to equal: 'boom'.
     (self expect: d line) to equal: 5] ensure: [d close]
  ]
]
