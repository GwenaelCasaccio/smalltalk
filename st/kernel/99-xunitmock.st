"Mocks (plan des tests, étape 4) : objets de substitution qui enregistrent les messages reçus.
 Un Mock n'a pas de superclasse (comme DbStub) : tout message passe par son doesNotUnderstand:.
 Les blocs de when: / verify: sont évalués en mode enregistrement : le message envoyé au mock y est
 noté au lieu d'être exécuté, d'où une syntaxe d'envoi ordinaire :
   repo := self mock: 'repo'.
   self when: [repo find: 3] answer: user.
   self verify: [repo save: Any] times: 1.
 Arguments : valeurs (=, identité pour un mock), ou critères (Any, Arg kindOf:, Arg capture,
 tout Matcher : Is greaterThan: 3)."

"un message reçu (ou enregistré) par un mock"
Object subclass: MockInvocation [
  | mock selector arguments seq verified |
  MockInvocation class >> mock: aMock selector: aSymbol arguments: anArray seq: n [ ^self new setMock: aMock selector: aSymbol arguments: anArray seq: n ]
  setMock: aMock selector: aSymbol arguments: anArray seq: n [ mock := aMock. selector := aSymbol. arguments := anArray. seq := n. verified := false ]
  mock [ ^mock ]
  selector [ ^selector ]
  arguments [ ^arguments ]
  seq [ ^seq ]
  verified [ ^verified ]
  verified: aBoolean [ verified := aBoolean ]
  "texte : repo at: 1 put: 'x'"
  description [
    | s kw |
    s := WriteStream on: (String new: 64).
    s nextPutAll: (Mock nameOf: mock).
    arguments isEmpty ifTrue: [s nextPutAll: ' '; nextPutAll: selector. ^s contents].
    kw := Mock keywordsOf: selector.
    (kw size = 1 and: [selector last ~= $:])
      ifTrue: [s nextPutAll: ' '; nextPutAll: selector; nextPutAll: ' '; nextPutAll: (Mock describeArgument: arguments first)]
      ifFalse: [kw doWithIndex: [:k :i | s nextPutAll: ' '; nextPutAll: k; nextPutAll: ' '; nextPutAll: (Mock describeArgument: (arguments at: i))]].
    ^s contents
  ]
  "vrai si ce message reçu correspond à un message attendu (arguments : valeurs ou critères)"
  matches: expected [
    | plain |
    (mock == expected mock and: [selector == expected selector]) ifFalse: [^false].
    plain := (1 to: arguments size) reject: [:i | Mock isArgCapture: (expected arguments at: i)].
    (plain allSatisfy: [:i | Mock argument: (arguments at: i) matches: (expected arguments at: i)]) ifFalse: [^false].
    "les captures ne notent que les messages qui correspondent"
    (1 to: arguments size) do: [:i | | m | m := expected arguments at: i. (Mock isArgCapture: m) ifTrue: [m matches: (arguments at: i)]].
    ^true
  ]
  printOn: aStream [ aStream nextPutAll: self description ]
]

"une réponse préparée : message attendu, action (bloc qui reçoit les arguments)"
Object subclass: MockStub [
  | expected action |
  MockStub class >> expected: anInvocation action: aBlock [ ^self new setExpected: anInvocation action: aBlock ]
  setExpected: anInvocation action: aBlock [ expected := anInvocation. action := aBlock ]
  expected [ ^expected ]
  answerFor: anInvocation [ ^action value: anInvocation arguments ]
]

"état d'un mock (hors du mock : il n'a pas de superclasse)"
Object subclass: MockState [
  | name ofClass strict stubs invocations |
  MockState class >> name: aString of: aClass strict: aBoolean [ ^self new setName: aString of: aClass strict: aBoolean ]
  setName: aString of: aClass strict: aBoolean [
    name := aString. ofClass := aClass. strict := aBoolean.
    stubs := OrderedCollection new. invocations := OrderedCollection new
  ]
  name [ ^name ]
  ofClass [ ^ofClass ]
  isStrict [ ^strict ]
  stubs [ ^stubs ]
  invocations [ ^invocations ]
  addStub: aStub [ stubs addFirst: aStub. ^aStub ]
  stubFor: anInvocation [ ^stubs detect: [:s | anInvocation matches: s expected] ifNone: [nil] ]
  reset [ stubs := OrderedCollection new. invocations := OrderedCollection new ]
]

"substitut (mandataire, 81-proxy.st) : tout message est noté, puis répondu par une réponse préparée,
 sinon nil (strict : échec du test). Messages de base répondus sans être notés s'ils ne sont pas
 préparés : = hash isNil notNil yourself printString printOn: displayString isKindOf: respondsTo: ;
 jamais notés : identityHash class basicClass ~~ mustBeBoolean. Un mock est un Proxy de son
 MockState, de gestionnaire MockHandler default ; Mock n'a que le protocole de classe."
Object subclass: Mock [
  Seq := 0.
  Mock class >> named: aString of: aClass strict: aBoolean [
    ^Proxy target: (MockState name: aString of: aClass strict: aBoolean) handler: MockHandler default
  ]
  Mock class >> isTestFramework [ ^true ]
  Mock class >> nextSeq [ ^Seq := Seq + 1 ]
  "vrai pour un mock (sans lui envoyer de message qu'il noterait) : seul le gestionnaire des mocks
   déballe un des siens"
  Mock class >> isMock: anObject [ ^(MockHandler default targetOf: anObject) notNil ]
  Mock class >> stateOf: aMock [ ^MockHandler default targetOf: aMock ]
  "mots-clés d'un sélecteur ('at:put:' → ('at:' 'put:') ; binaire : lui-même)"
  Mock class >> keywordsOf: aSymbol [
    | r start |
    r := OrderedCollection new. start := 1.
    1 to: aSymbol size do: [:i | (aSymbol at: i) = $: ifTrue: [r add: (aSymbol copyFrom: start to: i). start := i + 1]].
    r isEmpty ifTrue: [r add: aSymbol asString].
    ^r
  ]
  Mock class >> isArgCapture: anObject [ ^(self isMock: anObject) not and: [anObject isArgCapture] ]
  Mock class >> nameOf: anObject [ ^(self isMock: anObject) ifTrue: [(Mock stateOf: anObject) name] ifFalse: [Matcher print: anObject] ]
  Mock class >> describeArgument: anObject [
    (self isMock: anObject) ifTrue: [^(Mock stateOf: anObject) name].
    (anObject isKindOf: Matcher) ifTrue: [^'<' , anObject description , '>'].
    ^Matcher print: anObject
  ]
  "argument reçu / argument attendu (critère, mock : identité, sinon =)"
  Mock class >> argument: actual matches: expected [
    (self isMock: expected) ifTrue: [^actual == expected].
    (self isMock: actual) ifTrue: [^false].
    (expected isKindOf: Matcher) ifTrue: [^expected matches: actual].
    ^[expected = actual] on: Error do: [:e | false]
  ]
  "messages enregistrés pendant aBlock (mode enregistrement du processus)"
  Mock class >> record: aBlock [
    | env old rec |
    env := Processor activeProcess environment.
    old := env at: #mockRecording ifAbsent: [nil].
    rec := OrderedCollection new.
    env at: #mockRecording put: rec.
    [aBlock value] ensure: [env at: #mockRecording put: old].
    ^rec
  ]
  Mock class >> recording [ ^Processor activeProcess environment at: #mockRecording ifAbsent: [nil] ]

]

ProxyHandler subclass: MockHandler [
  Default := MockHandler new.
  MockHandler class >> default [ ^Default ]
  "sans état : le même gestionnaire pour tous les domaines"
  MockHandler class >> sharedVariables [ ^#(#Default) ]
  "l'état d'un mock ne passe jamais par une primitive"
  allowsUnwrapping [ ^false ]
  proxy: p target: t send: aSelector [ ^self mock: p state: t send: aSelector arguments: #() ]
  proxy: p target: t send: aSelector with: a [ ^self mock: p state: t send: aSelector arguments: {a} ]
  proxy: p target: t send: aSelector with: a with: b [ ^self mock: p state: t send: aSelector arguments: {a. b} ]
  proxy: p target: t send: aSelector with: a with: b with: c [ ^self mock: p state: t send: aSelector arguments: {a. b. c} ]
  proxy: p target: t send: aSelector withArguments: args [ ^self mock: p state: t send: aSelector arguments: args ]
  "un message reçu par le mock p (état mockState)"
  mock: p state: mockState send: aSelector arguments: args [
    | inv rec stub |
    "propres au mock, jamais notés : identité, classe, saut en ligne"
    aSelector == #identityHash ifTrue: [^self identityHashOf: p].
    (aSelector == #class or: [aSelector == #basicClass]) ifTrue: [^Mock].
    aSelector == #~~ ifTrue: [^(p == args first) not].
    aSelector == #mustBeBoolean ifTrue: [^NonBooleanReceiver signalOn: p named: 'a Mock'].
    inv := MockInvocation mock: p selector: aSelector arguments: args seq: Mock nextSeq.
    rec := Mock recording.
    rec isNil ifFalse: [
      self check: mockState understood: inv.
      rec add: inv.
      ^nil].
    stub := mockState stubFor: inv.
    stub isNil ifFalse: [mockState invocations add: inv. ^stub answerFor: inv].
    (self default: inv mock: p state: mockState) ifNotNil: [:a | ^a value].
    mockState invocations add: inv.
    self check: mockState understood: inv.
    mockState isStrict ifTrue: [^TestFailure new signal: 'message inattendu : ' , inv description].
    ^nil
  ]
  "réponse aux messages de base non préparés (dans un bloc, nil : pas de réponse par défaut)"
  default: inv mock: p state: mockState [
    | s a |
    s := inv selector. a := inv arguments.
    s == #= ifTrue: [^[p == a first]].
    s == #hash ifTrue: [^[self identityHashOf: p]].
    s == #isNil ifTrue: [^[false]].
    s == #notNil ifTrue: [^[true]].
    s == #yourself ifTrue: [^[p]].
    s == #printString ifTrue: [^['mock ' , mockState name]].
    s == #displayString ifTrue: [^['mock ' , mockState name]].
    s == #printOn: ifTrue: [^[a first nextPutAll: 'mock '; nextPutAll: mockState name. p]].
    s == #isKindOf: ifTrue: [^[mockState ofClass notNil and: [mockState ofClass == a first or: [mockState ofClass inheritsFrom: a first]]]].
    s == #respondsTo: ifTrue: [^[mockState ofClass notNil and: [mockState ofClass canUnderstand: a first]]].
    ^nil
  ]
  "mock d'une classe : seulement les messages qu'elle comprend"
  check: mockState understood: inv [
    (mockState ofClass notNil and: [(mockState ofClass canUnderstand: inv selector) not]) ifTrue: [
      ^TestFailure new signal: mockState name , ' (' , mockState ofClass name , ') ne comprend pas ' , inv selector printString]
  ]
]

Object extend [ isArgCapture [ ^false ] ]

"critères d'arguments : Arg any (aussi la globale Any), Arg kindOf:, Arg that:, Arg capture"
Matcher subclass: ArgCapture [
  | values |
  ArgCapture class >> new [ ^self basicNew setValues ]
  setValues [ values := OrderedCollection new ]
  isArgCapture [ ^true ]
  matches: aValue [ values add: aValue. ^true ]
  description [ ^'capture' ]
  "dernière valeur capturée (nil si aucune)"
  value [ ^values isEmpty ifTrue: [nil] ifFalse: [values last] ]
  values [ ^values ]
]

Object subclass: Arg [
  Arg class >> any [ ^Is anything ]
  Arg class >> equalTo: x [ ^Is equalTo: x ]
  Arg class >> kindOf: aClass [ ^Is kindOf: aClass ]
  Arg class >> that: aBlock [ ^Is satisfying: aBlock ]
  Arg class >> that: aBlock description: aString [ ^Is satisfying: aBlock description: aString ]
  Arg class >> capture [ ^ArgCapture new ]
]
Eval [ Smalltalk at: #Any put: Is anything ]

TestCase extend [
  "--- mocks : un nom (messages d'échec), une classe (seulement ses messages), strict (un message
   non préparé fait échouer le test)"
  mock: aName [ ^Mock named: aName of: nil strict: false ]
  mock: aName of: aClass [ ^Mock named: aName of: aClass strict: false ]
  strictMock: aName [ ^Mock named: aName of: nil strict: true ]
  strictMock: aName of: aClass [ ^Mock named: aName of: aClass strict: true ]
  "le message envoyé à un mock dans aBlock (le dernier : les arguments sont évalués avant)"
  mockMessageIn: aBlock [
    | rec |
    rec := Mock record: aBlock.
    rec isEmpty ifTrue: [^self fail: 'aucun message à un mock dans le bloc'].
    ^rec last
  ]
  "--- réponses préparées (la plus récente qui correspond l'emporte)"
  when: aBlock answer: aValue [ ^self when: aBlock do: [aValue] ]
  when: aBlock raise: anException [ ^self when: aBlock do: [anException signal] ]
  when: aBlock answerInSequence: aCollection [
    | rest |
    rest := OrderedCollection new. rest addAll: aCollection.
    ^self when: aBlock do: [rest size > 1 ifTrue: [rest removeFirst] ifFalse: [rest first]]
  ]
  "action : bloc sans argument, ou avec autant d'arguments que le message"
  when: aBlock do: actionBlock [
    | inv |
    inv := self mockMessageIn: aBlock.
    (actionBlock numArgs = 0 or: [actionBlock numArgs = inv arguments size]) ifFalse: [
      ^self fail: 'le bloc de when:do: doit avoir 0 ou ' , inv arguments size printString , ' arguments'].
    ^(Mock stateOf: inv mock) addStub: (MockStub expected: inv action: [:args |
      actionBlock numArgs = 0 ifTrue: [actionBlock value] ifFalse: [actionBlock valueWithArguments: args]])
  ]
  "--- vérifications des messages reçus"
  verify: aBlock [ ^self verify: aBlock count: [:n | n >= 1] text: 'au moins une fois' ]
  verify: aBlock times: k [ ^self verify: aBlock count: [:n | n = k] text: (self timesText: k) ]
  verify: aBlock atLeast: k [ ^self verify: aBlock count: [:n | n >= k] text: 'au moins ' , (self timesText: k) ]
  verify: aBlock atMost: k [ ^self verify: aBlock count: [:n | n <= k] text: 'au plus ' , (self timesText: k) ]
  verifyNever: aBlock [ ^self verify: aBlock count: [:n | n = 0] text: 'jamais' ]
  timesText: k [ ^k = 1 ifTrue: ['une fois'] ifFalse: [k printString , ' fois'] ]
  verify: aBlock count: countBlock text: aString [
    | exp found |
    exp := self mockMessageIn: aBlock.
    found := (Mock stateOf: exp mock) invocations select: [:i | i matches: exp].
    found do: [:i | i verified: true].
    (countBlock value: found size) ifTrue: [^found size].
    ^self fail: 'attendu : ' , exp description , ' ' , aString , (String with: (Character value: 10)) ,
      'obtenu : ' , (self timesText: found size) , ' ; ' , (self receivedText: exp mock)
  ]
  receivedText: aMock [
    | inv |
    inv := (Mock stateOf: aMock) invocations.
    inv isEmpty ifTrue: [^(Mock nameOf: aMock) , ' n''a rien reçu'].
    ^'reçus par ' , (Mock nameOf: aMock) , ' : ' , (Matcher join: (inv collect: [:i | i description]) asArray with: ', ')
  ]
  "les messages du bloc, reçus dans cet ordre (d'autres peuvent s'intercaler)"
  verifyInOrder: aBlock [
    | exps all k |
    exps := Mock record: aBlock.
    exps isEmpty ifTrue: [^self fail: 'aucun message à un mock dans le bloc'].
    all := OrderedCollection new.
    (exps collect: [:e | e mock]) asArray do: [:m | (all anySatisfy: [:x | x == m]) ifFalse: [all add: m]].
    all := (all inject: OrderedCollection new into: [:acc :m | acc addAll: (Mock stateOf: m) invocations; yourself]) asArray
      sort: [:a :b | a seq <= b seq]; yourself.
    k := 1.
    all do: [:inv | (k <= exps size and: [inv matches: (exps at: k)]) ifTrue: [inv verified: true. k := k + 1]].
    k > exps size ifTrue: [^true].
    ^self fail: 'attendu dans l''ordre : ' , (Matcher join: (exps collect: [:e | e description]) asArray with: ', ') ,
      (String with: (Character value: 10)) , 'obtenu : ' , (Matcher join: (all collect: [:i | i description]) asArray with: ', ') ,
      ' (manque à partir de : ' , (exps at: k) description , ')'
  ]
  "tous les messages reçus par le mock ont été vérifiés"
  verifyNoMoreInteractions: aMock [
    | rest |
    rest := (Mock stateOf: aMock) invocations reject: [:i | i verified].
    rest isEmpty ifTrue: [^true].
    ^self fail: 'messages non vérifiés : ' , (Matcher join: (rest collect: [:i | i description]) asArray with: ', ')
  ]
  invocationsOf: aMock [ ^(Mock stateOf: aMock) invocations copy ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Character Error Is Matcher NonBooleanReceiver Object OrderedCollection Processor Proxy ProxyHandler Smalltalk String
  TestCase TestFailure WriteStream"
