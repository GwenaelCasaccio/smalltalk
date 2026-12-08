"Lancement des tests (plan des tests, étape 3) : TestRunner (tests des fichiers chargés, CLI
 st --test, harnais), rapport JUnit XML (CI), commande des shells test."

TestResult extend [
  shellString [ ^self report ]
  "rapport JUnit XML : une suite par classe de test"
  junitXml [
    | s byClass |
    s := WriteStream on: (String new: 1024).
    byClass := OrderedCollection new.
    outcomes do: [:o | | e |
      e := byClass detect: [:a | a key = o className] ifNone: [byClass add: o className -> OrderedCollection new].
      e value add: o].
    s nextPutAll: '<?xml version="1.0" encoding="UTF-8"?>'; nl.
    s nextPutAll: '<testsuites tests="'; print: self runCount;
      nextPutAll: '" failures="'; print: self failures size;
      nextPutAll: '" errors="'; print: self errors size;
      nextPutAll: '" skipped="'; print: self skipped size;
      nextPutAll: '" time="'; nextPutAll: (TestResult seconds: self durationMs); nextPutAll: '">'; nl.
    byClass do: [:a | | os |
      os := a value.
      s nextPutAll: '  <testsuite name="'; nextPutAll: (TestResult xmlAttribute: a key);
        nextPutAll: '" tests="'; print: os size;
        nextPutAll: '" failures="'; print: (os select: [:o | o isFailure]) size;
        nextPutAll: '" errors="'; print: (os select: [:o | o isError]) size;
        nextPutAll: '" skipped="'; print: (os select: [:o | o isSkipped]) size;
        nextPutAll: '" time="'; nextPutAll: (TestResult seconds: (os inject: 0 into: [:t :o | t + o durationMs])); nextPutAll: '">'; nl.
      os do: [:o | self writeJunitCase: o on: s].
      s nextPutAll: '  </testsuite>'; nl].
    s nextPutAll: '</testsuites>'; nl.
    ^s contents
  ]
  writeJunitCase: o on: s [
    | name tag body |
    name := o selector , (o argument isNil ifTrue: [''] ifFalse: [' (' , o argument , ')']).
    s nextPutAll: '    <testcase classname="'; nextPutAll: (TestResult xmlAttribute: o className);
      nextPutAll: '" name="'; nextPutAll: (TestResult xmlAttribute: name);
      nextPutAll: '" time="'; nextPutAll: (TestResult seconds: o durationMs); nextPutAll: '"'.
    (o isPassed and: [o output isEmpty]) ifTrue: [s nextPutAll: '/>'; nl. ^self].
    s nextPutAll: '>'; nl.
    o isSkipped ifTrue: [s nextPutAll: '      <skipped message="'; nextPutAll: (TestResult xmlAttribute: (o message ifNil: [''])); nextPutAll: '"/>'; nl].
    o isProblem ifTrue: [
      tag := o isFailure ifTrue: ['failure'] ifFalse: ['error'].
      body := WriteStream on: (String new: 256).
      o location isNil ifFalse: [body nextPutAll: o location; nl].
      o frames do: [:f | body nextPutAll: f; nl].
      s nextPutAll: '      <'; nextPutAll: tag;
        nextPutAll: ' message="'; nextPutAll: (TestResult xmlAttribute: (o message ifNil: [o statusLabel]));
        nextPutAll: '" type="'; nextPutAll: (TestResult xmlAttribute: (o exceptionClass ifNil: [o status asString])); nextPutAll: '">';
        nextPutAll: (TestResult xml: body contents); nextPutAll: '</'; nextPutAll: tag; nextPutAll: '>'; nl].
    o output isEmpty ifFalse: [s nextPutAll: '      <system-out>'; nextPutAll: (TestResult xml: o output); nextPutAll: '</system-out>'; nl].
    s nextPutAll: '    </testcase>'; nl
  ]
  TestResult class >> xml: aString [
    | s |
    s := WriteStream on: (String new: aString size + 16).
    aString do: [:c |
      c = $& ifTrue: [s nextPutAll: '&amp;'] ifFalse: [
      c = $< ifTrue: [s nextPutAll: '&lt;'] ifFalse: [
      c = $> ifTrue: [s nextPutAll: '&gt;'] ifFalse: [
      c = $" ifTrue: [s nextPutAll: '&quot;'] ifFalse: [
      (c value < 32 and: [c value ~= 10 and: [c value ~= 9]]) ifTrue: [s nextPutAll: '&#'; print: c value; nextPut: $;] ifFalse: [s nextPut: c]]]]]].
    ^s contents
  ]
  TestResult class >> xmlAttribute: aString [
    | s |
    s := WriteStream on: (String new: aString size + 16).
    (self xml: aString) do: [:c | c value = 10 ifTrue: [s nextPutAll: '&#10;'] ifFalse: [c value = 9 ifTrue: [s nextPutAll: '&#9;'] ifFalse: [s nextPut: c]]].
    ^s contents
  ]
  "ms → secondes avec trois décimales"
  TestResult class >> seconds: ms [ ^(ms // 1000) printString , '.' , ((ms \\ 1000) printString: 10) in3 ]
]

String extend [
  "complété à gauche par des zéros sur trois chiffres (TestResult seconds:)"
  in3 [ ^(String new: (3 - self size max: 0) withAll: $0) , self ]
]

"lanceur : tests des classes définies depuis un repère (fichiers chargés), dernier résultat"
Object subclass: TestRunner [
  Before := nil.
  Last := nil.
  "repère : les classes de test existantes (les fichiers chargés ensuite définissent les leurs)"
  TestRunner class >> noteExisting [ Before := IdentitySet new. Before addAll: TestCase allTestClasses ]
  TestRunner class >> newTestClasses [
    ^TestCase allTestClasses reject: [:c | Before notNil and: [Before includes: c]]
  ]
  TestRunner class >> last [ ^Last ]
  TestRunner class >> last: aResult [ Last := aResult ]
  TestRunner class >> run: aSuite [ ^Last := aSuite run ]
  "suite des tests des fichiers chargés depuis le repère, filtrée par un motif (nil = tous)"
  TestRunner class >> newSuiteMatching: aPattern [
    | s |
    s := TestSuite forClasses: self newTestClasses named: 'tests'.
    ^aPattern isNil ifTrue: [s] ifFalse: [s matching: aPattern]
  ]
  "CLI st --test : rapport sur la sortie, JUnit XML dans un fichier, code de sortie 0 (tout passe)
   ou 1"
  TestRunner class >> cliRun: aPattern junit: aPath [
    | s r |
    s := self newSuiteMatching: aPattern.
    s isEmpty ifTrue: [Transcript showCr: 'aucun test'. self exitStatus: 1. ^nil].
    r := self run: s.
    Transcript showCr: r report.
    aPath isNil ifFalse: [[Fs write: aPath with: r junitXml] on: Error do: [:e | Transcript showCr: aPath , ' : ' , e messageText]].
    self exitStatus: (r isSuccess ifTrue: [0] ifFalse: [1]).
    ^r
  ]
  "CLI avec des fonctionnalités : features = {{chemin. texte}…} (lues par la CLI)"
  TestRunner class >> cliRun: aPattern junit: aPath features: features [
    | s r |
    s := self newSuiteMatching: aPattern.
    features do: [:f | | fs |
      fs := [FeatureRunner new suiteForSource: (f at: 2) uri: (f at: 1)] on: GherkinError do: [:e |
        Transcript showCr: (f at: 1) , ' : ' , e messageText. self exitStatus: 1. ^nil].
      s addAll: (aPattern isNil ifTrue: [fs tests] ifFalse: [(fs matching: aPattern) tests])].
    s isEmpty ifTrue: [Transcript showCr: 'aucun test'. self exitStatus: 1. ^nil].
    r := self run: s.
    Transcript showCr: r report.
    aPath isNil ifFalse: [[Fs write: aPath with: r junitXml] on: Error do: [:e | Transcript showCr: aPath , ' : ' , e messageText]].
    self exitStatus: (r isSuccess ifTrue: [0] ifFalse: [1]).
    ^r
  ]
  TestRunner class >> harnessRunFeatures: features [
    | r |
    r := self cliRun: nil junit: nil features: features.
    r isNil ifFalse: [Transcript showCr: 'SUNIT ' , r runCount printString , ' ' , r problems size printString]
  ]
  "harnais Rust (tests/smalltalk.rs) : rapport, ligne finale, code de sortie"
  TestRunner class >> harnessRun [
    | r |
    r := self cliRun: nil junit: nil.
    r isNil ifFalse: [Transcript showCr: 'SUNIT ' , r runCount printString , ' ' , r problems size printString]
  ]
  TestRunner class >> exitStatus: n [ ^Fs sys: 75 a: n printString b: '' ]
]

"commande des shells : test"
Command subclass: TestCommand [
  helpText [ ^'test all                    run every test of the system (TestCase subclasses)
  test class: Foo             the tests of a class (or its name)
  test matching: ''Foo*>>test*''  tests whose Class>>selector matches the glob
  test tagged: #slow          tests with this tag
  test failed                 run again the tests that did not pass last time
  test last                   the last result
  Result: a TestResult (report, outcomes, failures, errors, junitXml)' ]
  value [ ^self helpText ]
  all [ ^TestRunner run: TestSuite all ]
  class: aClassOrName [
    | c |
    c := aClassOrName isString ifTrue: [Smalltalk at: aClassOrName asSymbol ifAbsent: [nil]] ifFalse: [aClassOrName].
    (c notNil and: [(c isKindOf: Behavior) and: [c inheritsFrom: TestCase]]) ifFalse: [^RunError new signal: 'pas une classe de test : ' , aClassOrName printString].
    ^TestRunner run: c suite
  ]
  matching: aPattern [ ^TestRunner run: (TestSuite all matching: aPattern) ]
  tagged: aSymbol [ ^TestRunner run: (TestSuite all tagged: aSymbol) ]
  failed [
    TestRunner last isNil ifTrue: [^RunError new signal: 'aucun test lancé'].
    ^TestRunner run: TestRunner last problemSuite
  ]
  last [ ^TestRunner last ]
]

Eval [ Smalltalk at: 'test' put: TestCommand new ]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Behavior Command Error FeatureRunner Fs GherkinError IdentitySet Object OrderedCollection RunError
  Smalltalk String TestCase TestResult TestSuite Transcript WriteStream"
