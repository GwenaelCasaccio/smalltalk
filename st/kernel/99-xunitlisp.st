"Tests Lisp depuis Smalltalk (plan des tests Lisp, étape 5) : un fichier de tests Lisp (fonctions
 `test-…` sans paramètre, vérifications expect…, comme `lisp --test`) devient une suite de LispTest,
 lancée par le framework (TestRunner, Recette). Chaque test tourne dans une VM imbriquée
 (LispLocalDebuggee, DBG_OPEN avec `test=NOM`) : programme compilé avec le prélude et le lanceur,
 niveau principal, puis le test dans une copie de la VM (une erreur ne fait échouer que lui) ;
 l'issue vient de son rapport (PASS, FAIL et ses lignes, SKIP). Lisp runTests: 'chemin' rend un
 TestResult. Déboguer un test : session Lisp (debug-test=NOM : sans copie, arrêt sur l'erreur)."

LispDebuggee extend [
  "exécution libre jusqu'à la fin ou une erreur, par commandes bornées (`run`) : la VM hôte n'est
   jamais bloquée longtemps, les autres processus prennent leur tranche entre deux"
  runToEnd [
    [self command: 'run 1000000'. reason = 'budget'] whileTrue.
    ^reason
  ]
]

LispLocalDebuggee class extend [
  "programme de tests : aTestName lancé dans une copie de la VM imbriquée (`*` : tous)"
  openTest: aTestName source: aSource named: aName [ ^self open: aSource named: 'test=' , aTestName , ' ' , aName ]
]

"un test Lisp exécuté comme un test du framework"
TestCase subclass: LispTest [
  | source fileName lispName details where |
  LispTest class >> isAbstract [ ^true ]
  LispTest class >> defaultTimeoutMs [ ^60000 ]
  LispTest class >> source: aString file: aName test: aTestName [ ^self new setSource: aString file: aName test: aTestName ]
  setSource: aString file: aName test: aTestName [
    source := aString. fileName := aName. lispName := aTestName.
    self setSelector: aTestName asSymbol argument: nil text: nil
  ]
  source [ ^source ]
  fileName [ ^fileName ]
  lispName [ ^lispName ]
  details [ ^details ifNil: [#()] ]
  location [ ^where ]
  testName [ ^fileName , '>>' , lispName ]
  matchName [ ^self testName ]
  = other [ ^(other isKindOf: LispTest) and: [self testName = other testName] ]
  hash [ ^self testName hash ]
  tags [ ^#() ]
  hasTag: aSymbol [ ^false ]
  isIsolated [ ^false ]
  isExpectedFailure [ ^false ]
  timeoutMs [ ^self class defaultTimeoutMs ]
  newOutcome [ ^TestOutcome new className: fileName; selector: lispName asSymbol; argument: nil; yourself ]
  "nom de la session de débogage : le test sans copie, le débogueur s'arrête sur son erreur"
  debugName [ ^'debug-test=' , lispName , ' ' , fileName ]

  "--- exécution"
  runCase [
    | d |
    details := OrderedCollection new.
    where := nil.
    d := LispLocalDebuggee openTest: lispName source: source named: fileName.
    [d runToEnd] ensure: [d close].
    d isError ifTrue: [^self error: 'Lisp : ' , d errorMessage].
    self absorb: d output
  ]
  "rapport du lanceur : `PASS nom`, `SKIP nom: raison`, `FAIL nom` (ou hors d'un test) puis ses
   lignes en retrait (vérification `source:ligne: (forme)` et valeurs, ou erreur de la VM et pile)"
  absorb: lines [
    | mine passed skip |
    mine := false. passed := false. skip := nil.
    lines do: [:l |
      (l startsWith: ' ')
        ifTrue: [mine ifTrue: [details add: (l copyFrom: 3 to: l size)]]
        ifFalse: [
          mine := l = ('FAIL ' , lispName) or: [l = 'FAIL (hors d''un test)'].
          l = ('PASS ' , lispName) ifTrue: [passed := true].
          (l startsWith: 'SKIP ' , lispName , ':') ifTrue: [skip := (l copyFrom: lispName size + 7 to: l size) trimSeparators]]].
    skip isNil ifFalse: [^TestSkipped new signal: skip].
    details isEmpty ifTrue: [
      passed ifTrue: [^self].
      ^self error: 'test Lisp sans rapport : ' , lispName].
    where := self locationIn: details.
    (details detect: [:l | l startsWith: 'runtime error: '] ifNone: [nil])
      ifNotNil: [:l | ^self error: (l copyFrom: 16 to: l size)].
    ^self fail: 'vérification en échec'
  ]
  "premier endroit du fichier dans les détails : `source:ligne: (forme)` ou cadre `(source:ligne)`"
  locationIn: lines [
    | key |
    key := fileName , ':'.
    lines do: [:l | | i j |
      i := l indexOfSubstring: key.
      i > 0 ifTrue: [
        j := i + key size.
        [j <= l size and: [(l at: j) isDigit]] whileTrue: [j := j + 1].
        j > (i + key size) ifTrue: [^l copyFrom: i to: j - 1]]].
    ^nil
  ]
  "issue : les lignes du rapport en détail, l'endroit dans le fichier Lisp (pas la pile Smalltalk)"
  runProtected [
    | o |
    o := super runProtected.
    o details: self details asArray.
    o frames: #().
    o location: where.
    ^o
  ]
]

"suites de tests Lisp : textes ou fichiers"
Object subclass: LispTestRunner [
  "noms des tests d'un texte : `(define (test-…)` en début de ligne, sans paramètre, hors
   test-setup et test-teardown (mêmes règles que le lanceur)"
  LispTestRunner class >> testNamesIn: aString [
    | r |
    r := OrderedCollection new.
    aString splitLines do: [:l | | n i |
      (l startsWith: '(define (test-') ifTrue: [
        i := 10.
        [i <= l size and: [((l at: i) = $)) not and: [(l at: i) isSeparator not]]] whileTrue: [i := i + 1].
        n := l copyFrom: 10 to: i - 1.
        (i <= l size and: [(l at: i) = $) and: [(#('test-setup' 'test-teardown') includes: n) not and: [(r includes: n) not]]])
          ifTrue: [r add: n]]].
    ^r asArray
  ]
  suiteForSource: aString named: aName [ ^self suiteForSource: aString named: aName title: aName ]
  "suite intitulée aTitle (un fichier : son nom sans le répertoire)"
  suiteForSource: aString named: aName title: aTitle [
    | s |
    s := TestSuite named: aTitle.
    (self class testNamesIn: aString) do: [:n | s add: (LispTest source: aString file: aName test: n)].
    ^s
  ]
  suiteForFile: aPath [ ^self suiteForSource: (FileText on: aPath) contents named: aPath title: (aPath splitOn: $/) last ]
  runSource: aString named: aName [ ^TestRunner run: (self suiteForSource: aString named: aName) ]
  runFile: aPath [ ^TestRunner run: (self suiteForFile: aPath) ]
]

LispEnvironment extend [
  "tests Lisp d'un fichier (ou d'un texte) : TestResult (issues des tests, résumé)"
  runTests: aPath [ ^LispTestRunner new runFile: aPath ]
  runTests: aSource named: aName [ ^LispTestRunner new runSource: aSource named: aName ]
  testSuiteFor: aPath [ ^LispTestRunner new suiteForFile: aPath ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: FileText LispDebuggee LispEnvironment LispLocalDebuggee Object OrderedCollection TestCase
  TestOutcome TestRunner TestSkipped TestSuite"
