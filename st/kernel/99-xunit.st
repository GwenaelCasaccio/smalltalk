"Framework de tests (plan des tests, étape 1) : TestCase (méthodes test*, setUp / tearDown),
 TestOutcome (issue d'un test), TestResult (issues, comptes, rapport), TestSuite (choix des tests :
 classes, motifs, tags). Chaque test tourne dans son propre processus, avec un délai ; un test
 marqué isolé (classe : isolated → true, méthode : <isolated> ou <tag: #isolated>) tourne dans un conteneur
 remis à zéro depuis le système courant (rien de ce qu'il fait ne reste). Chargé après les
 conteneurs : leur modèle propre ne le contient pas (un clone du système courant, si)."

Behavior extend [
  "classe du framework de tests : ses cadres ne sont pas montrés dans la pile d'un échec"
  isTestFramework [ ^false ]
]

"échec d'une vérification (pas une Error : le code testé qui rattrape Error ne l'avale pas)"
Exception subclass: TestFailure [
  isResumable [ ^false ]
  description [ ^'assertion failed' ]
]

"test ignoré (self skip: 'raison')"
Exception subclass: TestSkipped [
  isResumable [ ^false ]
  description [ ^'skipped' ]
]

"issue d'un test : statut #passed #failed #error #skipped #expectedFailure #unexpectedPass #timeout,
 message, classe de l'exception, endroit (Classe>>sél ligne N), pile, durée, sortie du Transcript"
Object subclass: TestOutcome [
  | className selector argument status message exceptionClass location frames durationMs output details |
  TestOutcome class >> fromData: anArray [ ^self new setData: anArray ]
  className [ ^className ]
  className: aString [ className := aString ]
  selector [ ^selector ]
  selector: aSymbol [ selector := aSymbol ]
  argument [ ^argument ]
  argument: aString [ argument := aString ]
  status [ ^status ]
  status: aSymbol [ status := aSymbol ]
  message [ ^message ]
  message: aString [ message := aString ]
  exceptionClass [ ^exceptionClass ]
  exceptionClass: aString [ exceptionClass := aString ]
  location [ ^location ]
  location: aString [ location := aString ]
  frames [ ^frames ifNil: [#()] ]
  frames: anArray [ frames := anArray ]
  durationMs [ ^durationMs ifNil: [0] ]
  durationMs: n [ durationMs := n ]
  output [ ^output ifNil: [''] ]
  output: aString [ output := aString ]
  testName [ ^className , '>>' , selector , (argument isNil ifTrue: [''] ifFalse: [' (' , argument , ')']) ]
  isPassed [ ^status == #passed or: [status == #expectedFailure] ]
  isFailure [ ^status == #failed or: [status == #unexpectedPass] ]
  isError [ ^status == #error or: [status == #timeout] ]
  isSkipped [ ^status == #skipped ]
  isProblem [ ^self isFailure or: [self isError] ]
  "le test qui a donné cette issue (nil si sa classe a disparu)"
  testCase [
    | c |
    c := Smalltalk at: className asSymbol ifAbsent: [^nil].
    ^argument isNil ifTrue: [c selector: selector] ifFalse: [c selector: selector argumentText: argument]
  ]
  statusLabel [
    | t i |
    t := #(#passed 'réussi' #failed 'échec' #error 'erreur' #skipped 'ignoré' #expectedFailure 'échec attendu'
      #unexpectedPass 'réussi alors qu''il devait échouer' #timeout 'délai dépassé').
    i := t indexOf: status.
    ^i = 0 ifTrue: [status printString] ifFalse: [t at: i + 1]
  ]
  statusMark [
    self isPassed ifTrue: [^'✓']. self isSkipped ifTrue: [^'⊘']. self isFailure ifTrue: [^'✗']. ^'⚠'
  ]
  "description d'un test qui ne passe pas : nom, statut, endroit, message"
  reportText [
    | s |
    s := WriteStream on: (String new: 128).
    s nextPutAll: self statusMark; nextPutAll: ' '; nextPutAll: self testName; nextPutAll: ' : '; nextPutAll: self statusLabel.
    location isNil ifFalse: [s nextPutAll: ' ('; nextPutAll: location; nextPutAll: ')'].
    message isNil ifFalse: [
      s nl.
      message splitLines do: [:l | s nextPutAll: '    '; nextPutAll: l] separatedBy: [s nl]].
    self details do: [:l | s nl; nextPutAll: '    '; nextPutAll: l].
    ^s contents
  ]
  printOn: aStream [ aStream nextPutAll: self statusMark; nextPutAll: ' '; nextPutAll: self testName ]
  "données simples (copiées depuis un conteneur)"
  "lignes de détail (étapes d'un scénario, avec leur état)"
  details [ ^details ifNil: [#()] ]
  details: anArray [ details := anArray ]
  asData [ ^{className. selector. argument. status. message. exceptionClass. location. frames. durationMs. output. details} ]
  setData: a [
    className := a at: 1. selector := (a at: 2) asSymbol. argument := a at: 3. status := (a at: 4) asSymbol.
    message := a at: 5. exceptionClass := a at: 6. location := a at: 7. frames := a at: 8.
    durationMs := a at: 9. output := a at: 10. details := a size >= 11 ifTrue: [a at: 11] ifFalse: [nil]
  ]
]

"résultat d'une suite : issues dans l'ordre, auditeurs (#started:, #finished: à chaque test)"
Object subclass: TestResult [
  | outcomes listeners startMs endMs |
  TestResult class >> new [ ^self basicNew setUp ]
  setUp [ outcomes := OrderedCollection new. listeners := OrderedCollection new ]
  outcomes [ ^outcomes ]
  add: anOutcome [ outcomes add: anOutcome. self notify: #finished: with: anOutcome. ^anOutcome ]
  "aBlock reçoit (événement, objet) : #started: (le TestCase), #finished: (l'issue)"
  onEvent: aBlock [ listeners add: aBlock ]
  notify: event with: anObject [ listeners do: [:b | b value: event value: anObject] ]
  started [ startMs := Delay millisecondClock ]
  stopped [ endMs := Delay millisecondClock ]
  durationMs [ ^startMs isNil ifTrue: [0] ifFalse: [(endMs ifNil: [Delay millisecondClock]) - startMs] ]
  runCount [ ^outcomes size ]
  passed [ ^outcomes select: [:o | o isPassed] ]
  failures [ ^outcomes select: [:o | o isFailure] ]
  errors [ ^outcomes select: [:o | o isError] ]
  skipped [ ^outcomes select: [:o | o isSkipped] ]
  problems [ ^outcomes select: [:o | o isProblem] ]
  isSuccess [ ^outcomes allSatisfy: [:o | o isProblem not] ]
  outcomeFor: aName [ ^outcomes detect: [:o | o testName = aName] ifNone: [nil] ]
  "suite des tests qui ne passent pas (à relancer)"
  problemSuite [
    | s |
    s := TestSuite named: 'échecs'.
    self problems do: [:o | o testCase ifNotNil: [:t | s add: t]].
    ^s
  ]
  summary [
    | s |
    s := WriteStream on: (String new: 80).
    s print: self runCount; nextPutAll: (self runCount = 1 ifTrue: [' test, '] ifFalse: [' tests, ']);
      print: self passed size; nextPutAll: (self passed size > 1 ifTrue: [' réussis, '] ifFalse: [' réussi, ']);
      print: self failures size; nextPutAll: (self failures size > 1 ifTrue: [' échecs, '] ifFalse: [' échec, ']);
      print: self errors size; nextPutAll: (self errors size > 1 ifTrue: [' erreurs, '] ifFalse: [' erreur, ']);
      print: self skipped size; nextPutAll: (self skipped size > 1 ifTrue: [' ignorés'] ifFalse: [' ignoré']).
    ^s contents
  ]
  "les tests qui ne passent pas, puis le résumé"
  report [
    | s |
    s := WriteStream on: (String new: 256).
    self problems do: [:o | s nextPutAll: o reportText; nl].
    s nextPutAll: self summary.
    ^s contents
  ]
  printOn: aStream [ aStream nextPutAll: 'a TestResult('; nextPutAll: self summary; nextPutAll: ')' ]
]

"un test : une instance par méthode test* (et par donnée pour un test paramétré)"
Object subclass: TestCase [
  | testSelector testArgument testArgumentText cleanups |
  Pragmas := nil.
  IsolationWorld := nil.
  "--- côté classe : choix des tests"
  TestCase class >> selector: aSymbol [ ^self new setSelector: aSymbol argument: nil text: nil ]
  TestCase class >> selector: aSymbol argument: anObject [ ^self new setSelector: aSymbol argument: anObject text: anObject printString ]
  "test paramétré retrouvé par l'écriture de sa donnée (printString)"
  TestCase class >> selector: aSymbol argumentText: aString [
    (self dataFor: aSymbol) do: [:d | d printString = aString ifTrue: [^self selector: aSymbol argument: d]].
    ^nil
  ]
  "classe abstraite : pas de tests à elle (ses sous-classes en héritent)"
  TestCase class >> isAbstract [ ^self == TestCase ]
  "tous les tests de la classe en conteneur"
  TestCase class >> isolated [ ^false ]
  "délai par test (ms) ; <timeout: n> sur une méthode"
  TestCase class >> defaultTimeoutMs [ ^5000 ]
  "taille du tas du conteneur d'isolation (par demi-espace)"
  TestCase class >> isolationHeapBytes [ ^16777216 ]
  "tags de tous les tests de la classe (en plus des <tag: #x> de chaque méthode)"
  TestCase class >> tags [ ^#() ]
  "un processus créé par le test et encore vivant après lui est terminé ; vrai : c'est aussi un échec"
  TestCase class >> checksProcesses [ ^false ]
  "tests qui doivent échouer (sélecteurs)"
  TestCase class >> expectedFailures [ ^#() ]
  "sélecteurs des tests : test* sans argument, ou à un argument avec <data: #sélecteur>,
   définis par la classe ou ses superclasses (jusqu'à TestCase), triés"
  TestCase class >> testSelectors [
    | r c |
    r := Set new.
    c := self.
    [c notNil and: [c ~~ TestCase and: [c inheritsFrom: TestCase]]] whileTrue: [
      c selectors do: [:s | (self isTestSelector: s) ifTrue: [r add: s]].
      c := c superclass].
    ^r asArray sort: [:a :b | a <= b]; yourself
  ]
  TestCase class >> isTestSelector: aSymbol [
    (aSymbol size > 4 and: [(aSymbol copyFrom: 1 to: 4) = 'test']) ifFalse: [^false].
    aSymbol numArgs = 0 ifTrue: [^true].
    ^aSymbol numArgs = 1 and: [(self pragma: #data: of: aSymbol) notNil]
  ]
  "les tests de la classe (une instance par test et par donnée)"
  TestCase class >> buildTests [
    | r |
    r := OrderedCollection new.
    self isAbstract ifTrue: [^r].
    self testSelectors do: [:s |
      s numArgs = 0
        ifTrue: [r add: (self selector: s)]
        ifFalse: [ | names |
          names := Set new.
          (self dataFor: s) do: [:d | | t |
            t := self selector: s argument: d.
            "le nom identifie le test (suite, relance) : deux données de même écriture n'en feraient qu'un"
            (names includes: t testName) ifTrue: [
              ^self error: t testName , ' : deux données ont la même écriture (printString)'].
            names add: t testName.
            r add: t]]].
    ^r
  ]
  TestCase class >> dataFor: aSymbol [
    | p |
    p := self pragma: #data: of: aSymbol.
    p isNil ifTrue: [^#()].
    ^self new perform: (p at: 1)
  ]
  TestCase class >> suite [ ^(TestSuite named: self name) addAll: self buildTests; yourself ]
  TestCase class >> run [ ^self suite run ]
  TestCase class >> run: aSymbol [ ^(TestSuite named: self name) add: (self selector: aSymbol); run ]
  TestCase class >> allTestClasses [
    ^(TestCase allSubclasses reject: [:c | c isAbstract]) asArray sort: [:a :b | a name <= b name]; yourself
  ]

  "--- pragmas des méthodes de test (lus dans le source, gardés par méthode compilée) :
   <tag: #x> (ou <x>) <timeout: ms> <data: #sélecteur>"
  TestCase class >> pragmasOf: aSymbol [
    | m src |
    m := self lookupSelector: aSymbol.
    m isNil ifTrue: [^#()].
    Pragmas isNil ifTrue: [Pragmas := IdentityDictionary new].
    ^Pragmas at: m ifAbsent: [
      src := m source.
      Pragmas at: m put: ((src isNil or: [(src indexOf: $<) = 0])
        ifTrue: [#()]
        ifFalse: [[(StParser parseMethod: src) pragmas collect: [:p | p selector -> p arguments]] on: Error do: [:e | #()]])]
  ]
  TestCase class >> pragma: aKeyword of: aSymbol [
    (self pragmasOf: aSymbol) do: [:a | a key == aKeyword ifTrue: [^a value]].
    ^nil
  ]
  TestCase class >> lookupSelector: aSymbol [
    | c |
    c := self.
    [c notNil] whileTrue: [(c ownMethodAt: aSymbol) ifNotNil: [:m | ^m]. c := c superclass].
    ^nil
  ]
  TestCase class >> forgetPragmas [ Pragmas := nil ]

  "--- instance"
  setSelector: aSymbol argument: anObject text: aString [ testSelector := aSymbol. testArgument := anObject. testArgumentText := aString ]
  selector [ ^testSelector ]
  argument [ ^testArgument ]
  argumentText [ ^testArgumentText ]
  testName [ ^self class name , '>>' , testSelector , (testArgumentText isNil ifTrue: [''] ifFalse: [' (' , testArgumentText , ')']) ]
  printOn: aStream [ aStream nextPutAll: self testName ]
  "nom comparé aux motifs de TestSuite>>matching: (Classe>>sélecteur)"
  matchName [ ^self class name , '>>' , testSelector ]
  = other [ ^(other isKindOf: TestCase) and: [self testName = other testName] ]
  hash [ ^self testName hash ]
  tags [
    | r |
    r := OrderedCollection new. r addAll: self class tags.
    (self class pragmasOf: testSelector) do: [:a |
      a key == #tag: ifTrue: [r addAll: a value].
      "pragma unaire <isolated> = étiquette #isolated"
      (a key includes: $:) ifFalse: [r add: a key]].
    ^r asArray
  ]
  hasTag: aSymbol [ ^self tags includes: aSymbol ]
  isIsolated [ ^self class isolated or: [self hasTag: #isolated] ]
  timeoutMs [ ^(self class pragma: #timeout: of: testSelector) ifNil: [self class defaultTimeoutMs] ifNotNil: [:a | a at: 1] ]
  isExpectedFailure [ ^self class expectedFailures includes: testSelector ]

  "--- à redéfinir"
  setUp [ ]
  tearDown [ ]

  "--- vérifications de base (les vérifications fluentes : expect:, étape 2)"
  assert: aBoolean [ aBoolean == true ifFalse: [self fail: 'assertion failed'] ]
  assert: aBoolean description: aString [ aBoolean == true ifFalse: [self fail: aString] ]
  deny: aBoolean [ aBoolean == false ifFalse: [self fail: 'denial failed'] ]
  deny: aBoolean description: aString [ aBoolean == false ifFalse: [self fail: aString] ]
  assert: actual equals: expected [
    actual = expected ifFalse: [self fail: 'attendu ' , (self printValue: expected) , ', obtenu ' , (self printValue: actual)]
  ]
  should: aBlock raise: anExceptionClass [
    | raised |
    raised := false.
    aBlock on: anExceptionClass do: [:e | raised := true. e return: nil].
    raised ifFalse: [self fail: anExceptionClass name , ' attendue, rien n''a été signalé']
  ]
  shouldnt: aBlock raise: anExceptionClass [
    aBlock on: anExceptionClass do: [:e | self fail: anExceptionClass name , ' signalée : ' , e messageText]
  ]
  "propriété sur des valeurs générées selon des types (Property, 84-typesvaluesgen.st) : un échec du
   test donne le contre-exemple réduit et la graine (forAll:seed:check: pour rejouer)"
  forAll: types check: aBlock [ ^self forAll: types seed: 1 check: aBlock ]
  forAll: types seed: n check: aBlock [
    ^[Property forAll: types seed: n check: aBlock] on: PropertyFailure do: [:e | self fail: e messageText]
  ]
  fail [ ^self fail: 'échec' ]
  fail: aString [ ^TestFailure new signal: aString ]
  skip [ ^self skip: 'ignoré' ]
  skip: aString [ ^TestSkipped new signal: aString ]
  "écriture sûre d'une valeur dans un message (bornée, jamais d'erreur)"
  printValue: v [ ^ToolEval print: v max: 300 ]

  "--- exécution"
  performTest [ ^testArgument isNil ifTrue: [self perform: testSelector] ifFalse: [self perform: testSelector with: testArgument] ]
  "setUp, test, tearDown puis les nettoyages (addCleanup:, dans l'ordre inverse), même après un
   échec ; les processus créés par le test et encore vivants sont terminés"
  runCase [
    | before leaked finished |
    before := Process allProcesses.
    finished := false.
    [[self setUp. self performTest. finished := true]
      ensure: [finished ifTrue: [self tearDownAndCleanups] ifFalse: [self tearDownAfterError]]]
      ensure: [leaked := self stopProcessesCreatedSince: before].
    (leaked notEmpty and: [self class checksProcesses]) ifTrue: [
      self fail: 'processus laissés par le test : ' , (self namesOf: leaked)]
  ]
  "tearDown et nettoyages après une erreur ou un échec du test : ils tournent pendant le déroulement
   vers le gestionnaire de runProtected, qui est actif ; une erreur levée là ne trouverait aucun
   gestionnaire et suspendrait le processus du test (rapporté comme délai dépassé, sans l'erreur du
   test). Chacune est notée dans la sortie du test, la première erreur reste celle qui est rapportée"
  tearDownAfterError [
    [self tearDown] on: Error, TestFailure, TestSkipped do: [:e | self noteUnwindError: e in: 'tearDown'. e return: nil].
    self cleanupsAfterError
  ]
  cleanupsAfterError [
    | c |
    [cleanups notNil and: [cleanups notEmpty]] whileTrue: [
      c := cleanups removeFirst.
      [c value] on: Error, TestFailure, TestSkipped do: [:e | self noteUnwindError: e in: 'nettoyage'. e return: nil]]
  ]
  "après un test réussi : une erreur de tearDown est celle du test, les nettoyages tournent ensuite
   pendant le déroulement"
  tearDownAndCleanups [
    | done |
    done := false.
    [self tearDown. done := true] ensure: [done ifTrue: [self runCleanups] ifFalse: [self cleanupsAfterError]]
  ]
  noteUnwindError: anException in: aString [
    Transcript showCr: aString , ' après l''erreur du test : ' , ([anException messageText] on: Error do: [:e | nil]) printString
  ]
  "à faire après le test (rétablir un stub, fermer une ressource) ; le dernier ajouté d'abord"
  addCleanup: aBlock [ cleanups isNil ifTrue: [cleanups := OrderedCollection new]. cleanups addFirst: aBlock ]
  "une erreur levée par l'un est rapportée ; ceux qui restent tournent pendant le déroulement qui
   suit (cleanupsAfterError)"
  runCleanups [
    | c done |
    [cleanups notNil and: [cleanups notEmpty]] whileTrue: [
      c := cleanups removeFirst.
      done := false.
      [c value. done := true] ensure: [done ifFalse: [self cleanupsAfterError]]]
  ]
  namesOf: processes [
    | w |
    w := WriteStream on: (String new: 64).
    processes do: [:p | w nextPutAll: (p name ifNil: ['?'])] separatedBy: [w nextPutAll: ', '].
    ^w contents
  ]
  stopProcessesCreatedSince: before [
    | leaked me |
    me := Processor activeProcess.
    "le processus idle (priorité 0) est créé par l'ordonnanceur au premier besoin, parfois pendant un test"
    leaked := Process allProcesses reject: [:p | p == me or: [p isTerminated or: [p priority = 0 or: [before includes: p]]]].
    leaked do: [:p | p terminate].
    leaked notEmpty ifTrue: [Transcript showCr: 'processus terminés après le test : ' , leaked size printString].
    ^leaked
  ]
  "exécute le test et rend son issue (dans un processus à part, ou dans un conteneur)"
  run [ ^self isIsolated ifTrue: [self runIsolated] ifFalse: [self runInProcess] ]
  "le test dans son processus ; délai dépassé : processus terminé (ses ensure: s'exécutent)"
  runInProcess [
    | done outcome p start ms ok |
    Smalltalk isInContainer ifTrue: [^self runProtected].
    done := Semaphore new.
    start := Delay millisecondClock.
    p := [outcome := self runProtected. done signal] newProcess.
    p name: self testName.
    p resume.
    ms := self timeoutMs.
    ok := done waitTimeoutMs: ms.
    ok ifTrue: [^outcome].
    p terminate.
    ^self newOutcome
      status: #timeout;
      message: 'délai de ' , ms printString , ' ms dépassé';
      durationMs: Delay millisecondClock - start;
      yourself
  ]
  newOutcome [
    ^TestOutcome new className: self class name asString; selector: testSelector; argument: testArgumentText; yourself
  ]
  "exécution dans le processus courant : statut, message, endroit, pile, sortie, durée"
  runProtected [
    | o start out |
    o := self newOutcome.
    start := Delay millisecondClock.
    out := Transcript capture: [
      [self runCase. o status: #passed]
        on: TestFailure, TestSkipped, Error
        do: [:e | self note: e in: o. e return: nil]].
    o durationMs: Delay millisecondClock - start.
    o output: out.
    self isExpectedFailure ifTrue: [
      o isFailure
        ifTrue: [o status: #expectedFailure]
        ifFalse: [o isPassed ifTrue: [o status: #unexpectedPass; message: 'le test devait échouer']]].
    ^o
  ]
  note: anException in: anOutcome [
    | frames |
    anOutcome
      status: ((anException isKindOf: TestFailure) ifTrue: [#failed] ifFalse: [(anException isKindOf: TestSkipped) ifTrue: [#skipped] ifFalse: [#error]]);
      message: ([anException messageText] on: Error do: [:e | '?']);
      exceptionClass: anException class name asString.
    frames := self framesOf: anException.
    anOutcome frames: (frames collect: [:c | self describeFrame: c]) asArray.
    (frames detect: [:c | c homeContext receiver == self and: [(c homeContext method methodClass inheritsFrom: TestCase) or: [c homeContext method methodClass == self class]]] ifNone: [nil])
      ifNotNil: [:c | anOutcome location: (self describeFrame: c)]
  ]
  "cadres entre le signal et le test (sans la mécanique des exceptions ni du framework)"
  framesOf: anException [
    | c r |
    r := OrderedCollection new.
    c := anException signalerContext.
    [c notNil and: [c receiver == anException]] whileTrue: [c := c sender].
    [c notNil and: [c method selector ~~ #performTest or: [c receiver ~~ self]]] whileTrue: [
      "les méthodes du framework (vérifications) ne sont pas montrées"
      ((c receiver == self and: [c homeContext method methodClass == TestCase])
        or: [c homeContext method methodClass notNil and: [c homeContext method methodClass isTestFramework]])
          ifFalse: [r add: c].
      r size >= 40 ifTrue: [^r].
      c := c sender].
    ^r
  ]
  describeFrame: aContext [
    | line |
    line := [aContext currentLine] on: Error do: [:e | nil].
    ^aContext label , (line isNil ifTrue: [''] ifFalse: [' ligne ' , line printString])
  ]

  "--- isolation : le test tourne dans un conteneur remis à zéro depuis le système courant ;
   l'issue revient en données simples"
  runIsolated [
    | w r start |
    Smalltalk isInContainer ifTrue: [^self runProtected].
    start := Delay millisecondClock.
    r := [w := self class isolationWorld.
          w timeLimit: self timeoutMs.
          w evaluate: self isolatedSource budget: 1000000000000]
      on: WorldError do: [:e | ^self newOutcome status: #error; message: 'conteneur : ' , e messageText; durationMs: Delay millisecondClock - start; yourself].
    r isNil ifTrue: [
      ^self newOutcome status: #timeout; message: 'délai de ' , self timeoutMs printString , ' ms dépassé (conteneur)';
        durationMs: Delay millisecondClock - start; yourself].
    ^TestOutcome fromData: r
  ]
  isolatedSource [
    ^'(' , self class name , ' ' , (testArgument isNil
      ifTrue: ['selector: ' , testSelector symbolLiteral]
      ifFalse: ['selector: ' , testSelector symbolLiteral , ' argumentText: ' , testArgumentText quotedLiteral]) , ') runProtected asData'
  ]
  "conteneur d'isolation (un seul, remis à zéro à chaque test : sa mémoire n'est pas rendue)"
  TestCase class >> isolationWorld [
    | size |
    size := self isolationHeapBytes.
    (IsolationWorld isNil or: [IsolationWorld isDead or: [IsolationWorld size < size]])
      ifTrue: [IsolationWorld := World new: size]
      ifFalse: [IsolationWorld resetFrom: nil].
    ^IsolationWorld
  ]
]

"suite de tests : choix (classes, motifs Glob sur Classe>>sél, tags), exécution"
Object subclass: TestSuite [
  | name tests |
  TestSuite class >> named: aString [ ^self new setName: aString ]
  TestSuite class >> new [ ^self basicNew setName: 'suite' ]
  "tous les tests du système (classes non abstraites, par nom)"
  TestSuite class >> all [ ^self forClasses: TestCase allTestClasses named: 'tous les tests' ]
  TestSuite class >> forClass: aClass [ ^aClass suite ]
  TestSuite class >> forClasses: classes named: aString [
    | s |
    s := self named: aString.
    classes do: [:c | s addAll: c buildTests].
    ^s
  ]
  setName: aString [ name := aString. tests := OrderedCollection new ]
  name [ ^name ]
  tests [ ^tests ]
  size [ ^tests size ]
  isEmpty [ ^tests isEmpty ]
  add: aTest [ (tests includes: aTest) ifFalse: [tests add: aTest]. ^aTest ]
  addAll: aCollection [ aCollection do: [:t | self add: t] ]
  "sous-suite des tests qui vérifient aBlock"
  select: aBlock [ ^(TestSuite named: name) addAll: (tests select: aBlock); yourself ]
  "motif Glob (* ?) sur le nom Classe>>sélecteur"
  matching: aPattern [ ^self select: [:t | Glob match: aPattern name: t matchName] ]
  tagged: aSymbol [ ^self select: [:t | t hasTag: aSymbol] ]
  withoutTag: aSymbol [ ^self select: [:t | (t hasTag: aSymbol) not] ]
  run [ ^self run: TestResult new ]
  run: aResult [
    aResult started.
    tests do: [:t |
      aResult notify: #started: with: t.
      aResult add: t run].
    aResult stopped.
    ^aResult
  ]
  printOn: aStream [ aStream nextPutAll: 'a TestSuite('; nextPutAll: name; nextPutAll: ', '; print: tests size; nextPutAll: ' tests)' ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Behavior Delay Error Exception Glob IdentityDictionary Object OrderedCollection Process
  Processor Property PropertyFailure Semaphore Set Smalltalk StParser String ToolEval Transcript World WorldError WriteStream"
