"Framework de tests, étape 1 : TestCase, issues, suites, délai, isolation (vérifié par la sortie,
 pas par le framework lui-même)"
Object subclass: XuLog [
  XuLog class >> log [ ^Smalltalk at: #XuEvents ifAbsent: [Smalltalk at: #XuEvents put: OrderedCollection new] ]
]

TestCase subclass: XuBasicTest [
  | value |
  setUp [ XuLog log add: 'setUp ' , self selector. value := 41 ]
  tearDown [ XuLog log add: 'tearDown ' , self selector ]
  testPasses [ self assert: value + 1 = 42 ]
  testFails [
    value := value + 1.
    self assert: value equals: 43
  ]
  testErrors [ ^1 / 0 ]
  testDnu [ ^nil fooBar ]
  testSkips [ self skip: 'pas aujourd''hui'. self fail ]
  testPrints [ Transcript show: 'bonjour'. self assert: true ]
  testRaise [ self should: [#() at: 3] raise: Error. self shouldnt: [3 + 4] raise: Error ]
  testRaiseMissing [ self should: [3 + 4] raise: ZeroDivide ]
  testExpected [ self fail: 'connu' ]
  testExpectedPasses [ self assert: true ]
  testLoops [ <timeout: 200> [true] whileTrue ]
  testTagged [ <tag: #slow> <tag: #db> <fast> self assert: true ]
  helper [ ^'pas un test' ]
  test [ ^'trop court pour un test' ]
]
XuBasicTest class extend [ expectedFailures [ ^#(#testExpected #testExpectedPasses) ] ]

"classe abstraite : ses tests passent par les sous-classes"
TestCase subclass: XuAbstractTest [
  XuAbstractTest class >> isAbstract [ ^self == XuAbstractTest ]
  subject [ ^self subclassResponsibility ]
  testNotEmpty [ self deny: self subject isEmpty ]
]
XuAbstractTest subclass: XuArrayTest [ subject [ ^#(1 2) ] ]
XuAbstractTest subclass: XuStringTest [ subject [ ^'' ] ]

TestCase subclass: XuDataTest [
  squares [ ^#(#(2 4) #(3 9) #(4 15)) ]
  testSquare: pair [ <data: #squares> self assert: (pair at: 1) * (pair at: 1) equals: (pair at: 2) ]
]

"isolation : ce que fait le test ne reste pas"
TestCase subclass: XuIsolatedTest [
  testChangesTheSystem [
    <isolated>
    Smalltalk at: #XuLeak put: 42.
    Object compile: 'xuLeak [ ^42 ]'.
    Transcript show: 'dans le conteneur'.
    self assert: (Smalltalk at: #XuLeak) = 42
  ]
  testFailsInside [ <tag: #isolated> self assert: 1 equals: 2 ]
  testLoopsInside [ <tag: #isolated> <timeout: 100> [true] whileTrue ]
  testNotIsolated [ self assert: (Smalltalk includesKey: #XuLeak) not ]
]

"tearDown qui lève : après une erreur ou un échec du test, cette erreur est notée dans la sortie et
 celle du test est rapportée (et non un délai dépassé : elle ne trouvait aucun gestionnaire)"
TestCase subclass: XuTearDownTest [
  XuTearDownTest class >> defaultTimeoutMs [ ^2000 ]
  setUp [ self addCleanup: [self error: 'boom in cleanup'] ]
  tearDown [ self error: 'boom in tearDown' ]
  testFails [ self assert: 1 equals: 2 ]
  testRaises [ self error: 'boom in test' ]
  testPasses [ self assert: true ]
  testPassesWithCleanup [ self addCleanup: [self error: 'second cleanup'] ]
]

Eval [ | r o |
  XuBasicTest testSelectors printNl.
  (XuBasicTest selector: #testTagged) tags printNl.
  ((XuBasicTest selector: #testLoops) timeoutMs) printNl.
  r := XuBasicTest run.
  r summary displayNl.
  r report displayNl.
  r runCount printNl.
  r isSuccess printNl.
  (r outcomes collect: [:x | x selector -> x status]) asArray printNl.
  "setUp et tearDown autour de chaque test, même en échec ou délai dépassé"
  (XuLog log select: [:e | (e indexOfSubstring: 'Fails') > 0 or: [(e indexOfSubstring: 'Loops') > 0]]) asArray printNl.
  o := r outcomeFor: 'XuBasicTest>>testFails'.
  o location printNl.
  o message printNl.
  o exceptionClass printNl.
  o frames printNl.
  (r outcomeFor: 'XuBasicTest>>testErrors') exceptionClass printNl.
  (r outcomeFor: 'XuBasicTest>>testErrors') location printNl.
  (r outcomeFor: 'XuBasicTest>>testDnu') message printNl.
  (r outcomeFor: 'XuBasicTest>>testPrints') output printNl.
  (r outcomeFor: 'XuBasicTest>>testLoops') message printNl.
  "relancer les échecs"
  (r problemSuite tests collect: [:t | t selector]) asArray printNl.
  "suites : motifs et tags"
  ((XuBasicTest suite matching: '*>>testRaise*') tests collect: [:t | t selector]) asArray printNl.
  ((XuBasicTest suite tagged: #db) tests collect: [:t | t selector]) asArray printNl.
  ((XuBasicTest suite withoutTag: #slow) size) printNl.
  "abstraite et héritage"
  XuAbstractTest buildTests size printNl.
  (XuArrayTest run) summary displayNl.
  (XuStringTest run) report displayNl.
  "paramétré"
  r := XuDataTest run.
  r report displayNl.
  (XuDataTest selector: #testSquare: argumentText: '(3 9 )') printNl.
  ((TestSuite forClasses: {XuArrayTest. XuDataTest} named: 'deux') size) printNl.
  "isolé"
  r := XuIsolatedTest run.
  r report displayNl.
  (r outcomeFor: 'XuIsolatedTest>>testChangesTheSystem') output printNl.
  (Smalltalk includesKey: #XuLeak) printNl.
  (Object includesSelector: #xuLeak) printNl.
  (r outcomeFor: 'XuIsolatedTest>>testFailsInside') location printNl.
  "écoute"
  o := OrderedCollection new.
  r := TestResult new.
  r onEvent: [:ev :x | o add: ev].
  (XuArrayTest suite) run: r.
  o asArray printNl.
  (TestCase allTestClasses includes: XuDataTest) printNl.
  (TestCase allTestClasses includes: XuAbstractTest) printNl.
  "tearDown et nettoyage qui lèvent"
  r := XuTearDownTest run.
  r report displayNl.
  (r outcomeFor: 'XuTearDownTest>>testFails') output displayNl
]
