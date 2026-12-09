"Framework de tests, étape 9 : application Recette (tests) (arbre, filtre, lancement en arrière-plan,
 issue, échecs relancés, surveillance) et marques du Browser"
TestCase subclass: XtGoodTest [
  testOne [ (self expect: 1 + 1) to equal: 2 ]
  testTwo [ <tag: #fast> self assert: true ]
]
TestCase subclass: XtBadTest [
  testBroken [ (self expect: 'abc') to equal: 'abd' ]
  testFine [ self assert: true ]
]

Eval [ | s d t wait has line |
  s := Screen width: 120 height: 40.
  d := Desktop on: s.
  wait := [[t isRunning] whileTrue: [(Delay forMilliseconds: 20) wait]. d draw].
  has := [:x | d draw. s lines anySatisfy: [:l | (l indexOfSubstring: x) > 0]].
  line := [:x | d draw. t labelOf: ((t tree rows detect: [:r | (r at: 1) label asString = x]) at: 1)].
  (Application descriptorNamed: 'Recette (tests)') notNil printNl.
  t := d launch: TestRunnerTool.
  t class printNl.
  (d launch: 'Recette (tests)') == t.
  (has value: 'XtGoodTest') printNl.
  "filtre : seulement les classes qui ont un test correspondant"
  t filter text: 'Xt'. t refreshTree.
  (t tree rows collect: [:r | (r at: 1) label]) asArray printNl.
  "lancer une classe (r sur la classe choisie)"
  t tree moveTo: (t tree rows findFirstIndex: [:r | (r at: 1) label = 'XtBadTest']).
  t window focusView: t tree.
  d handleEvent: $r value.
  wait value.
  (line value: 'XtBadTest') printNl.
  (line value: 'testBroken') printNl.
  (line value: 'testFine') printNl.
  t lastResult summary printNl.
  "issue d'un test"
  t tree moveTo: (t tree rows findFirstIndex: [:r | (r at: 1) label = 'testBroken']).
  (t detail text splitLines first: 2) printNl.
  ((t detail text indexOfSubstring: 'obtenu : ''abc''') > 0) printNl.
  "tout, puis ce qui n'est pas passé"
  d handleEvent: (Key withCtrl: $r value).
  wait value.
  (t lastResult runCount) printNl.
  (line value: 'XtGoodTest') printNl.
  d handleEvent: $f value.
  wait value.
  (t lastResult outcomes collect: [:o | o testName]) asArray printNl.
  "tag"
  t filter text: '@fast'. t refreshTree.
  (t tree rows collect: [:r | (r at: 1) label]) asArray printNl.
  t filter text: ''. t refreshTree.
  "fonctionnalité ajoutée"
  Fs mkdir: '/w'.
  Fs write: '/w/x.feature' with: 'Feature: Mini
  Scenario: Ok
    When I evaluate "3 + 4"
    Then the result is "7"
'.
  t addFeaturePath: '/w/x.feature'.
  (has value: 'Mini  (/w/x.feature)') printNl.
  t tree moveTo: (t tree rows findFirstIndex: [:r | (r at: 1) kind == #feature]).
  d handleEvent: $r value.
  wait value.
  (t labelOf: (t tree rows detect: [:r | (r at: 1) kind == #feature]) first) printNl.
  "tests Lisp : un fichier .lisp, chaque test dans une VM imbriquée ; issue, code, débogage"
  Fs write: '/w/t.lisp' with: '(define (test-ok) (expect-eq (+ 1 2) 3))
(define (test-ko)
  (expect-eq (* 2 2) 5))
'.
  t addFeaturePath: '/w/t.lisp'.
  (has value: 't.lisp  (/w/t.lisp)') printNl.
  t tree moveTo: (t tree rows findFirstIndex: [:r | (r at: 1) label = 't.lisp  (/w/t.lisp)']).
  t tree expand: t tree selectedNode.
  d handleEvent: $r value.
  wait value.
  ((t tree rows select: [:r | (r at: 1) isTest and: [(r at: 1) object isKindOf: LispTest]]) collect: [:r | t labelOf: (r at: 1)]) asArray printNl.
  t tree moveTo: (t tree rows findFirstIndex: [:r | (r at: 1) label = 'test-ko']).
  t showDetail.
  "durée exclue : elle dépend du rythme"
  (t detail text splitLines reject: [:l | l startsWith: '(']) do: [:l | l displayNl].
  d handleEvent: $b value.
  d draw.
  (d applications detect: [:a | a class == TextEditor]) view row printNl.
  d activate: t window.
  "surveillance : un changement de code relance"
  d handleEvent: $w value.
  t isWatching printNl.
  d handleEvent: (Key withCtrl: $r value).
  wait value.
  XtGoodTest compile: 'testThree [ self assert: 3 > 2 ]'.
  t checkWatch.
  wait value.
  (t lastResult outcomes anySatisfy: [:o | o selector == #testThree]) printNl.
  d handleEvent: $w value.
  t isWatching printNl.
  "Browser : marques du dernier lancement, action des tests"
  t runSuite: XtBadTest suite. wait value.
  [| b |
    b := Browser openIn: d.
    b selectClass: XtBadTest.
    b selList labels printNl.
    b canRunTests printNl.
    b selectClass: Object.
    b canRunTests printNl] value
]
