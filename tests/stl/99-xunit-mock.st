"Framework de tests, étape 4 : mocks (réponses préparées, vérifications, critères d'arguments,
 ordre, mocks stricts et d'une classe) ; les tests qui échouent exprès montrent leurs messages"
Object subclass: XmRepository [
  find: id [ ^nil ]
  save: anObject [ ^anObject ]
  delete: id [ ^nil ]
  at: k put: v [ ^v ]
]
Object subclass: XmService [
  | repo log |
  XmService class >> on: aRepo log: aLog [ ^self new setRepo: aRepo log: aLog ]
  setRepo: aRepo log: aLog [ repo := aRepo. log := aLog ]
  rename: id to: aName [
    | u |
    u := repo find: id.
    u isNil ifTrue: [log warn: 'absent'. ^nil].
    u at: #name put: aName.
    repo save: u.
    log info: 'renommé'.
    ^u
  ]
]

TestCase subclass: XmTest [
  | repo log service |
  setUp [
    repo := self mock: 'repo'.
    log := self mock: 'log'.
    service := XmService on: repo log: log
  ]
  testStubAndVerify [
    | user |
    user := Dictionary new.
    self when: [repo find: 3] answer: user.
    (self expect: (service rename: 3 to: 'Bob')) to beIdenticalTo: user.
    (self expect: (user at: #name)) to equal: 'Bob'.
    self verify: [repo save: user] times: 1.
    self verify: [log info: Any].
    self verifyNever: [log warn: Any].
    self verifyInOrder: [repo find: 3. repo save: user. log info: 'renommé'].
    self verify: [repo find: Any].
    self verifyNoMoreInteractions: repo
  ]
  testLenientAnswersNil [
    (self expect: (service rename: 9 to: 'x')) to beNil.
    self verify: [log warn: 'absent']
  ]
  testMostRecentStubWins [
    self when: [repo find: Any] answer: #any.
    self when: [repo find: 1] answer: #one.
    (self expect: (repo find: 1)) to equal: #one.
    (self expect: (repo find: 2)) to equal: #any
  ]
  testMatchersAndCapture [
    | c |
    c := Arg capture.
    self when: [repo find: (Is greaterThan: 10)] answer: #big.
    self when: [repo find: (Arg kindOf: String)] answer: #name.
    (self expect: (repo find: 50)) to equal: #big.
    (self expect: (repo find: 'x')) to equal: #name.
    (self expect: (repo find: 5)) to beNil.
    repo save: 1. repo save: 2.
    self verify: [repo save: c] times: 2.
    (self expect: c values asArray) to equal: #(1 2).
    (self expect: c value) to equal: 2
  ]
  testActions [
    | seen |
    self when: [repo at: Any put: Any] do: [:k :v | seen := k -> v. v * 2].
    (self expect: (repo at: #a put: 4)) to equal: 8.
    (self expect: seen) to equal: #a -> 4.
    self when: [repo delete: Any] raise: ZeroDivide.
    (self expect: [repo delete: 1]) to raise: ZeroDivide.
    self when: [repo find: 1] answerInSequence: #(10 20).
    (self expect: {repo find: 1. repo find: 1. repo find: 1}) to equal: #(10 20 20)
  ]
  testBasicMessages [
    (self expect: repo = repo) to beTrue.
    (self expect: repo isNil) to beFalse.
    (self expect: repo printString) to equal: 'mock repo'.
    (self expect: (Set new add: repo; add: repo; yourself)) to haveSize: 1.
    (self expect: repo ~~ log) to beTrue.
    (self expect: (Mock isMock: repo)) to beTrue.
    (self expect: (self invocationsOf: repo)) to beEmpty
  ]
  testMockArgumentsAreComparedByIdentity [
    repo save: log.
    self verify: [repo save: log].
    self verifyNever: [repo save: repo]
  ]
  "--- échecs voulus (messages)"
  testWrongCount [ repo save: 1. self verify: [repo save: Any] times: 2 ]
  testNeverCalled [ repo find: 1. self verify: [repo save: Any] ]
  testCalledWhenItShouldNot [ log warn: 'x'. self verifyNever: [log warn: Any] ]
  testWrongOrder [ repo find: 1. repo save: 2. self verifyInOrder: [repo save: 2. repo find: 1] ]
  testNoMore [ repo find: 1. repo save: 2. self verify: [repo find: 1]. self verifyNoMoreInteractions: repo ]
  testStrict [ | m | m := self strictMock: 'strict'. self when: [m size] answer: 3. m size. m foo: 1 bar: 2 ]
  testOfClass [ | m | m := self mock: 'typed' of: XmRepository. m find: 1. m fly ]
  testOfClassInWhen [ | m | m := self mock: 'typed' of: XmRepository. self when: [m fly] answer: 1 ]
  testNoMockInBlock [ self when: [3 + 4] answer: 1 ]
  testBadActionBlock [ self when: [repo at: 1 put: 2] do: [:x | x] ]
]

Eval [ | r |
  r := XmTest run.
  r report displayNl.
  (r passed collect: [:o | o selector]) asArray printNl
]
