"Le framework de tests vérifié par lui-même (en plus des tests golden tests/stl/99-xunit-*.st)"
TestCase subclass: XunitSampleTest [
  testPasses [ self assert: true ]
  testFails [ (self expect: 1) to equal: 2 ]
]
XunitSampleTest class extend [ isAbstract [ ^true ] ]
TestCase subclass: XunitTinyTest [ testOne [ self assert: 1 < 2 ] ]

TestCase subclass: XunitSelfTest [
  outcomeOf: aSelector [ ^(XunitSampleTest selector: aSelector) run ]
  testAPassingTestPasses [ (self expect: (self outcomeOf: #testPasses) status) to equal: #passed ]
  testAFailingTestFails [
    | o |
    o := self outcomeOf: #testFails.
    (self expect: o status) to equal: #failed.
    (self expect: o message) to containText: 'égal à 2'.
    (self expect: o location) to equal: 'XunitSampleTest>>testFails ligne 1'
  ]
  testAbstractClassesHaveNoTests [ (self expect: XunitSampleTest buildTests) to beEmpty ]
  testExpectationsAnswerTheirSubject [ (self expect: ((self expect: 42) to beKindOf: Integer)) to equal: 42 ]
  testJunitEscapes [
    (self expect: (TestResult xml: 'a<b & "c"')) to equal: 'a&lt;b &amp; &quot;c&quot;'.
    (self expect: (TestResult seconds: 1234)) to equal: '1.234'.
    (self expect: (TestResult seconds: 5)) to equal: '0.005'
  ]
  testTheCommandRunsAClass [
    | r |
    r := test class: 'XunitTinyTest'.
    (self expect: r summary) to equal: '1 test, 1 réussi, 0 échec, 0 erreur, 0 ignoré'.
    (self expect: test last) to beIdenticalTo: r.
    (self expect: [test class: 'Object']) to raise: RunError
  ]
]
