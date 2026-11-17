"Framework de tests, étape 5 : méthodes remplacées le temps d'un test (classe, côté classe, un seul
 objet), espions, globales, nettoyages, processus laissés"
Object subclass: XsGreeter [
  | name |
  XsGreeter class >> named: s [ ^self new setName: s ]
  XsGreeter class >> default [ ^self named: 'monde' ]
  setName: s [ name := s ]
  name [ ^name ]
  greeting [ ^'bonjour ' , name ]
  greet: other [ ^self greeting , ' et ' , other ]
  shout [ ^self greeting asUppercase ]
]
XsGreeter subclass: XsPolite [ greeting [ ^'bien le ' , super greeting ] ]

TestCase subclass: XsTest [
  testStubAClass [
    self stub: XsGreeter selector: #greeting answer: 'salut'.
    (self expect: (XsGreeter named: 'a') shout) to equal: 'SALUT'.
    (self expect: ((XsGreeter named: 'a') greet: 'b')) to equal: 'salut et b'
  ]
  testStubClassSide [
    | s |
    s := self stub: XsGreeter class selector: #default answer: 42.
    (self expect: XsGreeter default) to equal: 42.
    (self expect: s callCount) to equal: 1
  ]
  testStubWithArguments [
    | s |
    s := self stub: XsGreeter selector: #greet: do: [:rcv :other | rcv name , '+' , other].
    (self expect: ((XsGreeter named: 'a') greet: 'b')) to equal: 'a+b'.
    (self expect: s lastArguments) to equal: #('b').
    self stub: XsGreeter selector: #greet: do: [:other | other].
    (self expect: ((XsGreeter named: 'a') greet: 'c')) to equal: 'c'
  ]
  testStubOneObject [
    | a b |
    a := XsGreeter named: 'a'. b := XsGreeter named: 'b'.
    self stub: a selector: #greeting answer: 'coucou'.
    (self expect: a shout) to equal: 'COUCOU'.
    (self expect: b shout) to equal: 'BONJOUR B'
  ]
  testSpy [
    | s |
    s := self spy: XsGreeter selector: #greeting.
    (self expect: (XsGreeter named: 'a') shout) to equal: 'BONJOUR A'.
    (self expect: ((XsPolite named: 'p') greet: 'q')) to equal: 'bien le bonjour p et q'.
    (self expect: s callCount) to equal: 2.
    (self expect: ((s calls at: 1) at: 1) name) to equal: 'a'
  ]
  testStubInheritedMethodInASubclass [
    self stub: XsPolite selector: #shout answer: 'chut'.
    (self expect: (XsPolite named: 'p') shout) to equal: 'chut'.
    (self expect: (XsGreeter named: 'g') shout) to equal: 'BONJOUR G'
  ]
  testRaise [
    self stub: XsGreeter selector: #greeting raise: ZeroDivide.
    (self expect: [(XsGreeter named: 'a') shout]) to raise: ZeroDivide
  ]
  testStubToday [
    self stubToday: (Date year: 2030 month: 1 day: 2).
    (self expect: Date today isoString) to equal: '2030-01-02'
  ]
  testGlobals [
    self replaceGlobal: #XsConfig with: 7.
    self replaceGlobal: #Transcript with: (WriteStream on: String new).
    Transcript nextPutAll: 'capturé'.
    (self expect: (Smalltalk at: #XsConfig)) to equal: 7
  ]
  testCleanupsRunInReverseOrder [
    self addCleanup: [(Smalltalk at: #XsCleanLog) add: 1].
    self addCleanup: [(Smalltalk at: #XsCleanLog) add: 2]
  ]
  testCleanupsRunAfterAFailure [
    self stub: XsGreeter selector: #greeting answer: 'x'.
    self fail: 'exprès'
  ]
  testLeavesAProcess [ [(Delay forSeconds: 100) wait] newProcess name: 'dormeur'; resume ]
  testTooManyArguments [ self stub: XsGreeter selector: #greet: do: [:a :b :c | 1] ]
]
XsTest class extend [ expectedFailures [ ^#(#testCleanupsRunAfterAFailure) ] ]

TestCase subclass: XsStrictProcessTest [
  testLeaves [ [(Delay forSeconds: 100) wait] newProcess name: 'dormeur'; resume ]
]
XsStrictProcessTest class extend [ checksProcesses [ ^true ] ]

Eval [ | r |
  Smalltalk at: #XsCleanLog put: OrderedCollection new.
  r := XsTest run.
  r report displayNl.
  (r outcomeFor: 'XsTest>>testLeavesAProcess') output printNl.
  "tout est rétabli"
  (XsGreeter named: 'z') shout printNl.
  XsGreeter default name printNl.
  ((XsPolite named: 'p') greet: 'q') printNl.
  (XsGreeter selectors reject: [:s | #(#name #setName: #greeting #greet: #shout) includes: s]) printNl.
  (XsGreeter class selectors includes: #default) printNl.
  (XsPolite selectors) printNl.
  Date today printNl.
  (Smalltalk includesKey: #XsConfig) printNl.
  Transcript class printNl.
  (Smalltalk at: #XsCleanLog) asArray printNl.
  (Process allProcesses anySatisfy: [:p | p name = 'dormeur']) printNl.
  (XsStrictProcessTest run) report displayNl
]
