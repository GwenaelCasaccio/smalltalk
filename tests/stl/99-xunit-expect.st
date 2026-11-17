"Framework de tests, étape 2 : vérifications fluentes et matchers ; chaque test échoue exprès
 (ou passe) pour montrer le message obtenu"
TestCase subclass: XeTest [
  testEqualOk [ (self expect: 3 + 4) to equal: 7 ]
  testEqual [ (self expect: 3 + 4) to equal: 8 ]
  testNotEqual [ (self expect: 7) not to equal: 7 ]
  testNil [ (self expect: 3) to beNil ]
  testNotNil [ (self expect: nil) not to beNil ]
  testIdentical [ (self expect: 'ab' copy) to beIdenticalTo: 'ab' ]
  testKind [ (self expect: 3) to beKindOf: String ]
  testMember [ (self expect: 3) to beMemberOf: SmallInteger ]
  testCompare [ (self expect: 3) to beGreaterThan: 5 ]
  testBetween [ (self expect: 9) to beBetween: 1 and: 5 ]
  testBetweenOk [ (self expect: 3) to beBetween: 1 and: 5; beAtLeast: 3; beAtMost: 3; beLessThan: 4 ]
  testInclude [ (self expect: #(1 2 3)) to include: 4 ]
  testIncludeAll [ (self expect: #(1 2 3)) to includeAll: #(2 5 6) ]
  testSize [ (self expect: #(1 2)) to haveSize: 3 ]
  testEmpty [ (self expect: 'x') to beEmpty ]
  testNotEmpty [ (self expect: '') not to beEmpty ]
  testStrings [ (self expect: 'bonjour monde') to startWith: 'bon'; endWith: 'monde'; containText: 'jour m'; matchRegex: '^b.*e$' ]
  testStart [ (self expect: 'bonjour') to startWith: 'jour' ]
  testRegex [ (self expect: 'abc') to matchRegex: '\d+' ]
  testTextDiff [ (self expect: 'un
deux
trois') to equal: 'un
2
trois' ]
  testCollectionDiff [ (self expect: #(1 2 3 4)) to equal: #(1 3 4 5) ]
  testSatisfy [ (self expect: 3) to satisfy: [:x | x even] description: 'pair' ]
  testAll [ (self expect: #(2 4 5 6)) to allSatisfy: [:x | x even] ]
  testAllMatcher [ (self expect: #(2 4 6)) to allSatisfy: (Is greaterThan: 2) ]
  testCombined [ (self expect: 12) to match: (Is greaterThan: 3) & (Is lessThan: 10) ]
  testCombinedOk [ (self expect: 7) to match: ((Is greaterThan: 3) & (Is lessThan: 10)) | Is nilValue ]
  testAnyOf [ (self expect: 'x') to match: (Is anyOf: {Is nilValue. Is kindOf: Integer}) ]
  testNotMatcher [ (self expect: 4) to match: (Is not: (Is equalTo: 4)) ]
  testRespond [ (self expect: 3) to respondTo: #fooBar ]
  testRaiseOk [ (self expect: [1 / 0]) to raise: ZeroDivide; raise: Error withMessage: 'division by zero' ]
  testRaiseNothing [ (self expect: [3 + 4]) to raise: ZeroDivide ]
  testRaiseMessage [ (self expect: [self error: 'bof']) to raise: Error withMessage: 'boum' ]
  testRaiseSatisfying [ (self expect: [#() first]) to raise: Error satisfying: [:e | e messageText isEmpty] ]
  testNotRaise [ (self expect: [1 / 0]) not to raise: ZeroDivide ]
  testNotRaiseOk [ (self expect: [3 / 1]) not to raise: Error ]
  testChange [ | c | c := OrderedCollection new. (self expect: [c add: 1; add: 2]) to change: [c size] by: 1 ]
  testChangeOk [ | c | c := OrderedCollection new. (self expect: [c add: 1]) to change: [c size] from: 0 to: 1; change: [c size] ]
  testNoChange [ | c | c := 5. (self expect: [c := 5]) to change: [c] ]
  testValueReturned [ self assert: ((self expect: 42) to equal: 42) = 42 ]
  testAssertMatches [ self assert: 3 matches: Is nilValue ]
  testOtherErrorPropagates [ (self expect: [nil foo]) to raise: ZeroDivide ]
]

Eval [ | r |
  r := XeTest run.
  r summary displayNl.
  r report displayNl.
  (r passed collect: [:o | o selector]) asArray printNl.
  "hors d'un test : TestFailure directement"
  [(Expectation on: 3 for: nil) to equal: 4] on: TestFailure do: [:e | e messageText displayNl].
  ((Is greaterThan: 3) & (Is lessThan: 10)) printNl.
  ((Is equalTo: 4) not) description printNl.
  ((Is equalTo: 4) not not) description printNl
]
