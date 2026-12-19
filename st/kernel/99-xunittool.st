"Application des tests (plan des tests, étape 9) : arbre des tests du système (classes, tests) et
 des fonctionnalités Gherkin (fichiers, scénarios), filtre (texte, @tag), lancement en arrière-plan
 (sélection, tout, ce qui n'est pas passé), progression, issue détaillée (message, pile, étapes,
 sortie), aller au code, relancer sous le débogueur, export JUnit, mode surveillance (relance quand
 le code change). Browser : état du dernier lancement à côté des méthodes de test, « Lancer les tests
 de la classe »."

"un nœud de l'arbre : #class (classe de test), #feature (fichier .feature), #test (un test ou un
 scénario)"
Object subclass: TestTreeNode [
  | kind object label children |
  TestTreeNode class >> kind: aSymbol object: anObject label: aString [ ^self new setKind: aSymbol object: anObject label: aString ]
  setKind: aSymbol object: anObject label: aString [ kind := aSymbol. object := anObject. label := aString ]
  kind [ ^kind ]
  object [ ^object ]
  label [ ^label ]
  isTest [ ^kind == #test ]
  children [ ^children ifNil: [#()] ]
  children: aCollection [ children := aCollection ]
  "les tests sous ce nœud"
  tests [ ^self isTest ifTrue: [{object}] ifFalse: [self children collect: [:c | c object]] ]
]

Application subclass: TestRunnerTool [
  | window tree detail filter progress status outcomes lastResult job running featurePaths featureSuites watching watchVersion watchTimer lastSuite |
  "initiale du menu des applications : R (T est pris par Transcript, B par Bloc-notes dans les tests)"
  TestRunnerTool class >> appName [ ^'Recette (tests)' ]
  TestRunnerTool class >> appDescription [ ^'tests du système (TestCase), scénarios Gherkin et tests Lisp : lancer, résultats, pile, déboguer' ]
  TestRunnerTool class >> appCategory [ ^'Développement' ]
  TestRunnerTool class >> isSingleInstance [ ^true ]
  TestRunnerTool class >> defineActions: a [
    | act tree |
    super defineActions: a.
    act := [:n :l :cat :blk | (a name: n label: l do: blk) category: cat; yourself].
    tree := [:t | t treeHasFocus].
    (act value: #runSelected value: 'Lancer la sélection' value: 'Tests' value: [:t | t runSelected]) enabled: tree.
    act value: #runAll value: 'Tout lancer' value: 'Tests' value: [:t | t runAll].
    act value: #runFailed value: 'Relancer ce qui n''est pas passé' value: 'Tests' value: [:t | t runFailed].
    (act value: #stop value: 'Interrompre' value: 'Tests' value: [:t | t stop]) enabled: [:t | t isRunning].
    (act value: #debug value: 'Déboguer le test' value: 'Tests' value: [:t | t debugSelected]) enabled: tree.
    (act value: #browse value: 'Aller au code' value: 'Tests' value: [:t | t browseSelected]) enabled: tree.
    (act value: #watch value: 'Surveiller (relancer quand le code change)' value: 'Tests' value: [:t | t toggleWatch])
      checked: [:t | t isWatching].
    act value: #addFeatures value: 'Ajouter des fonctionnalités…' value: 'Fichiers' value: [:t | t addFeatures].
    act value: #addLispTests value: 'Lisp : fichier de tests…' value: 'Fichiers' value: [:t | t addLispTests].
    act value: #exportJunit value: 'Exporter en JUnit…' value: 'Fichiers' value: [:t | t exportJunit].
    act value: #reload value: 'Recharger la liste' value: 'Affichage' value: [:t | t reload].
    act value: #typeCoverage value: 'Couverture des types' value: 'Affichage' value: [:t | t showTypeCoverage].
    act value: #focusFilter value: 'Filtrer' value: 'Affichage' value: [:t | t focusFilter].
    (act value: #expandAll value: 'Tout déplier' value: 'Affichage' value: [:t | t expandAll]) enabled: tree
  ]
  TestRunnerTool class >> defineKeys: k [
    super defineKeys: k.
    #(#('r' #runSelected) #('Ctrl-R' #runAll) #('f' #runFailed) #('Ctrl-C' #stop) #('d' #debug) #('b' #browse)
      #('w' #watch) #('Ctrl-O' #addFeatures) #('g' #reload) #('Ctrl-F' #focusFilter) #('*' #expandAll))
      do: [:p | k bind: (p at: 1) to: (p at: 2)]
  ]
  TestRunnerTool class >> openIn: aDesktop [ ^aDesktop sync: [(self launchIn: aDesktop)] ]
  "outil ouvert sur une classe de test (Browser) et lancement de ses tests"
  TestRunnerTool class >> openIn: aDesktop runClass: aClass [
    | t |
    t := self openIn: aDesktop.
    t selectClass: aClass.
    t runSuite: aClass suite.
    ^t
  ]
  "le dernier outil ouvert (marques du Browser)"
  TestRunnerTool class >> current [
    Desktop current isNil ifTrue: [^nil].
    ^Desktop current applications detect: [:a | a class == TestRunnerTool] ifNone: [nil]
  ]

  start [
    | left right root |
    outcomes := Dictionary new.
    featurePaths := OrderedCollection new.
    featureSuites := Dictionary new.
    running := false. watching := false.
    filter := Input new.
    filter placeholder: 'filtre : texte ou @tag (Ctrl-F)'.
    filter on: #changed do: [:m | self refreshTree].
    filter onAccept: [:t | window focusView: tree].
    tree := Tree roots: #() children: [:n | n children].
    tree leafBlock: [:n | n isTest].
    tree labelBlock: [:n | self labelOf: n].
    tree on: #highlighted do: [:m | self showDetail].
    tree on: #selected do: [:m | self runSelected].
    progress := ProgressBar new.
    detail := TextView new.
    detail readOnly: true.
    status := Label new.
    left := Vertical new.
    left add: filter size: (Constraint fixed: 1).
    left add: tree size: (Constraint fr: 1).
    right := Vertical new.
    right add: progress size: (Constraint fixed: 1).
    right add: detail size: (Constraint fr: 1).
    root := Vertical new.
    root add: ((Horizontal new) gap: 1; add: (Block on: left title: 'Tests') size: (Constraint fr: 2); add: (Block on: right title: 'Issue') size: (Constraint fr: 3); yourself)
      size: (Constraint fr: 1).
    root add: status size: (Constraint fixed: 1).
    window := self open: root title: 'Recette (tests)'.
    window floatBounds: (desktop area insetBy: 1).
    desktop relayout.
    window menuBlock: [self contextMenuEntries].
    window onClose: [:w | self stopWatch. job isNil ifFalse: [job abort]].
    self reload.
    window focusView: tree.
    self updateStatus
  ]
  window [ ^window ]
  tree [ ^tree ]
  detail [ ^detail ]
  filter [ ^filter ]
  progress [ ^progress ]
  status [ ^status ]
  lastResult [ ^lastResult ]
  outcomes [ ^outcomes ]
  isRunning [ ^running == true ]
  isWatching [ ^watching == true ]
  treeHasFocus [ ^window notNil and: [window knownFocusView == tree] ]

  "--- arbre"
  reload [
    featureSuites := Dictionary new.
    featurePaths do: [:p | self loadFeature: p].
    self refreshTree
  ]
  loadFeature: aPath [
    | s |
    s := [(aPath endsWith: '.lisp')
        ifTrue: [LispTestRunner new suiteForFile: aPath]
        ifFalse: [FeatureRunner new suiteForFile: aPath]]
      on: Error do: [:e | self message: aPath , ' : ' , e messageText. nil].
    s isNil ifFalse: [featureSuites at: aPath put: s]
  ]
  "nœuds visibles d'après le filtre (texte dans Classe>>sélecteur, ou @tag)"
  rootNodes [
    | text r keep |
    text := filter text trimSeparators.
    keep := [:t | text isEmpty or: [
      (text first = $@)
        ifTrue: [t hasTag: (text copyFrom: 2 to: text size) asSymbol]
        ifFalse: [(t matchName indexOfSubstringIgnoringCase: text) > 0]]].
    r := OrderedCollection new.
    TestCase allTestClasses do: [:c | | tests |
      tests := c buildTests select: keep.
      tests isEmpty ifFalse: [
        r add: ((TestTreeNode kind: #class object: c label: c name)
          children: (tests collect: [:t | TestTreeNode kind: #test object: t label: (self testLabelOf: t)]) asArray; yourself)]].
    (featureSuites keys asArray sort: [:a :b | a <= b]) do: [:p | | tests |
      tests := (featureSuites at: p) tests select: keep.
      tests isEmpty ifFalse: [
        r add: ((TestTreeNode kind: #feature object: p label: (featureSuites at: p) name , '  (' , p , ')')
          children: (tests collect: [:t | TestTreeNode kind: #test object: t label: (self testLabelOf: t)]) asArray; yourself)]].
    ^r asArray
  ]
  testLabelOf: aTest [
    (aTest isKindOf: LispTest) ifTrue: [^aTest lispName].
    ^(aTest isKindOf: ScenarioTest)
      ifTrue: [aTest pickle name , (aTest argumentText isNil ifTrue: [''] ifFalse: [' (' , aTest argumentText , ')'])]
      ifFalse: [aTest selector , (aTest argumentText isNil ifTrue: [''] ifFalse: [' ' , aTest argumentText])]
  ]
  refreshTree [
    | sel |
    sel := tree selectedNode.
    tree setRoots: self rootNodes children: [:n | n children].
    tree leafBlock: [:n | n isTest].
    tree labelBlock: [:n | self labelOf: n].
    (filter text trimSeparators notEmpty) ifTrue: [self expandAll].
    sel isNil ifFalse: [self selectNodeLike: sel].
    self showDetail.
    desktop invalidate
  ]
  expandAll [ tree rows copy do: [:r | ((r at: 1) isTest) ifFalse: [tree expand: (r at: 1)]] ]
  selectNodeLike: aNode [
    tree rows doWithIndex: [:r :i | | n |
      n := r at: 1.
      (n kind == aNode kind and: [n label = aNode label]) ifTrue: [^tree moveTo: i]]
  ]
  selectClass: aClass [
    tree rows doWithIndex: [:r :i | ((r at: 1) kind == #class and: [(r at: 1) object == aClass]) ifTrue: [
      tree expand: (r at: 1). ^tree moveTo: i]]
  ]
  "marque : ✓ réussi, ✗ échec, ⚠ erreur, ⊘ ignoré ; un groupe : ✗ ou ⚠ si un des siens, ✓ si tous"
  labelOf: aNode [ ^(self markOf: aNode) , ' ' , aNode label ]
  markOf: aNode [
    | os |
    aNode isTest ifTrue: [^(outcomes at: aNode object testName ifAbsent: [nil]) ifNil: [' '] ifNotNil: [:o | o statusMark]].
    os := aNode children collect: [:c | outcomes at: c object testName ifAbsent: [nil]].
    (os anySatisfy: [:o | o notNil and: [o isFailure]]) ifTrue: [^'✗'].
    (os anySatisfy: [:o | o notNil and: [o isError]]) ifTrue: [^'⚠'].
    (os notEmpty and: [os allSatisfy: [:o | o notNil and: [o isProblem not]]]) ifTrue: [^'✓'].
    (os anySatisfy: [:o | o notNil]) ifTrue: [^'·'].
    ^' '
  ]
  focusFilter [ window focusView: filter ]

  "--- issue de l'élément choisi"
  showDetail [
    | n |
    n := tree selectedNode.
    detail text: (n isNil ifTrue: [''] ifFalse: [self detailOf: n]).
    self updateStatus
  ]
  detailOf: aNode [
    | w |
    w := WriteStream on: (String new: 512).
    aNode isTest ifTrue: [^self detailOfTest: aNode object].
    w nextPutAll: aNode label; nl; nl.
    aNode children do: [:c | | o |
      o := outcomes at: c object testName ifAbsent: [nil].
      w nextPutAll: (self markOf: c); nextPutAll: ' '; nextPutAll: c label.
      o isNil ifFalse: [w nextPutAll: '  ('; print: o durationMs; nextPutAll: ' ms)'].
      w nl].
    ^w contents
  ]
  detailOfTest: aTest [
    | o w |
    o := outcomes at: aTest testName ifAbsent: [nil].
    o isNil ifTrue: [^aTest testName , (String with: (Character value: 10)) , '(pas encore lancé : r ou Entrée)'].
    w := WriteStream on: (String new: 512).
    w nextPutAll: o reportText; nl.
    w nextPutAll: '(' , o durationMs printString , ' ms)'; nl.
    o frames isEmpty ifFalse: [w nl; nextPutAll: 'Pile :'; nl. o frames do: [:f | w nextPutAll: '  '; nextPutAll: f; nl]].
    o output isEmpty ifFalse: [w nl; nextPutAll: 'Sortie :'; nl; nextPutAll: o output; nl].
    ^w contents
  ]
  updateStatus [
    status isNil ifTrue: [^self].
    status text: (running
      ifTrue: ['en cours : ' , progress value printString , ' / ' , (progress total ifNil: [0]) printString]
      ifFalse: [lastResult isNil ifTrue: ['r : lancer la sélection · Ctrl-R : tout · f : échecs · d : déboguer · b : code · w : surveiller']
        ifFalse: [lastResult summary , ' (' , lastResult durationMs printString , ' ms)' , (watching ifTrue: [' · surveillance'] ifFalse: [''])]])
  ]

  "--- lancements (en arrière-plan : l'interface reste libre)"
  "--- couverture des types (épique #258, étape 8) : paquets des tests choisis (ou de tous), à côté
   des résultats ; un paquet de tests « X-Tests » ou « X Tests » couvre aussi X"
  TestRunnerTool class >> packagesOfTests: tests [
    | names |
    names := OrderedCollection new.
    tests do: [:t | | cat |
      cat := t class category.
      cat isNil ifFalse: [
        (names includes: cat) ifFalse: [names add: cat].
        #('-Tests' ' Tests' '-Test' ' Test') do: [:suffix |
          ((cat endsWith: suffix) and: [cat size > suffix size]) ifTrue: [| base |
            base := cat copyFrom: 1 to: cat size - suffix size.
            (names includes: base) ifFalse: [names add: base]]]]].
    ^names asArray
  ]
  TestRunnerTool class >> typeCoverageOf: tests [
    | pkgs |
    pkgs := self packagesOfTests: tests.
    pkgs isEmpty ifTrue: [^'aucun paquet'].
    ^(TypeCoverage packages: pkgs) report
  ]
  showTypeCoverage [
    | tests |
    tests := self selectedTests.
    tests isEmpty ifTrue: [tests := TestSuite all tests].
    desktop message: 'Couverture des types…'.
    ToolJob run: [[self class typeCoverageOf: tests] on: Error do: [:e | 'Erreur : ' , e messageText]]
      in: desktop then: [:r | Workspace openIn: desktop text: '"Couverture des types des paquets testés"' , (String with: (Character value: 10)) , r]
  ]
  selectedTests [ | n | n := tree selectedNode. ^n isNil ifTrue: [#()] ifFalse: [n tests] ]
  runSelected [ self runTests: self selectedTests named: 'sélection' ]
  runAll [
    | s |
    s := TestSuite all.
    featureSuites do: [:fs | s addAll: fs tests].
    self runSuite: s.
    lastSuite := #all
  ]
  runFailed [
    lastResult isNil ifTrue: [^self message: 'rien n''a encore été lancé'].
    self runTests: (lastResult problems collect: [:o | self testFor: o]) named: 'échecs'
  ]
  "test (ou scénario) correspondant à une issue"
  testFor: anOutcome [
    tree rows do: [:r | ((r at: 1) isTest and: [(r at: 1) object testName = anOutcome testName]) ifTrue: [^(r at: 1) object]].
    featureSuites do: [:fs | fs tests do: [:t | t testName = anOutcome testName ifTrue: [^t]]].
    ^anOutcome testCase
  ]
  runTests: aCollection named: aString [
    | s |
    s := TestSuite named: aString.
    aCollection do: [:t | t isNil ifFalse: [s add: t]].
    s isEmpty ifTrue: [^self message: 'aucun test'].
    self runSuite: s
  ]
  runSuite: aSuite [
    | r |
    running ifTrue: [^self message: 'des tests tournent déjà (Ctrl-C : interrompre)'].
    running := true.
    lastSuite := aSuite.
    "les marques du Browser suivent le lancement"
    TestRunner last: nil.
    r := TestResult new.
    progress total: aSuite size; value: 0.
    r onEvent: [:ev :x | ev == #finished: ifTrue: [self post: [self noteOutcome: x]]].
    self updateStatus.
    desktop invalidate.
    job := ToolJob run: [[aSuite run: r] on: UserInterrupt do: [:e | r stopped. e return: r]] in: desktop grace: 0 then: [:res |
      running := false. job := nil.
      lastResult := r.
      TestRunner last: r.
      self showDetail.
      self message: r summary.
      desktop invalidate]
  ]
  noteOutcome: anOutcome [
    outcomes at: anOutcome testName put: anOutcome.
    progress advance: 1.
    self updateStatus.
    (tree selectedNode notNil and: [tree selectedNode isTest and: [tree selectedNode object testName = anOutcome testName]])
      ifTrue: [self showDetail].
    tree invalidate
  ]
  stop [ job isNil ifFalse: [job interrupt] ]
  message: aString [ desktop message: aString ]

  "--- au code, sous le débogueur"
  browseSelected [
    | n t b |
    n := tree selectedNode.
    n isNil ifTrue: [^self].
    n kind == #feature ifTrue: [^TextEditor openIn: desktop file: n object].
    n kind == #class ifTrue: [b := Browser openIn: desktop. ^b selectClass: n object].
    t := n object.
    (t isKindOf: ScenarioTest) ifTrue: [^TextEditor openIn: desktop file: (t pickle uri ifNil: [^self])].
    (t isKindOf: LispTest) ifTrue: [^self browseLispTest: t].
    b := Browser openIn: desktop.
    b navigateTo: (BrowserLocation env: b environment className: t class name asString meta: false selector: t selector)
  ]
  "relance le test choisi sans rattraper ses erreurs : le débogueur s'ouvre sur la première"
  debugSelected [
    | n t |
    n := tree selectedNode.
    (n isNil or: [n isTest not]) ifTrue: [^self message: 'choisir un test'].
    t := n object.
    (t isKindOf: LispTest) ifTrue: [^self debugLispTest: t].
    ToolJob run: [
      [t runCase] on: Error do: [:e | (Debugger handle: e) == #abandon ifTrue: [e return: nil] ifFalse: [e pass]].
      nil] in: desktop grace: 0 then: [:r | self message: 'débogage de ' , t testName , ' terminé']
  ]

  "test Lisp : le fichier, à l'endroit de l'échec s'il y en a un (sinon à la définition du test)"
  browseLispTest: aTest [
    | e loc line |
    loc := (outcomes at: aTest testName ifAbsent: [nil]) ifNotNil: [:o | o location].
    line := loc isNil
      ifTrue: [(aTest source splitLines findFirst: [:l | l startsWith: '(define (' , aTest lispName , ')']) max: 1]
      ifFalse: [((loc splitOn: $:) last) asNumber].
    e := TextEditor openIn: desktop file: aTest fileName.
    e sync: [e view goToLine: line]
  ]
  "test Lisp : session de débogage (VM imbriquée, le test sans copie), menée jusqu'à son erreur"
  debugLispTest: aTest [
    | s |
    s := [LispSession source: aTest source named: aTest debugName] on: LispError do: [:e | ^self message: e messageText].
    s debuggee continue.
    LispSessionsTool openDebuggerOn: s in: desktop
  ]

  "--- fichiers"
  addFeatures [ self chooseTestFile: 'Fonctionnalité (.feature)' filter: '*.feature' ]
  addLispTests [ self chooseTestFile: 'Tests Lisp (.lisp)' filter: '*.lisp' ]
  chooseTestFile: aTitle filter: aPattern [
    desktop chooseFile: aTitle in: Fs cwd filter: aPattern then: [:p | self addFeaturePath: p]
  ]
  addFeaturePath: aPath [
    (featurePaths includes: aPath) ifFalse: [featurePaths add: aPath].
    self loadFeature: aPath.
    self refreshTree
  ]
  exportJunit [
    lastResult isNil ifTrue: [^self message: 'rien n''a encore été lancé'].
    desktop chooseNewFile: 'Rapport JUnit' initial: 'tests.xml' then: [:p |
      Fs write: p with: lastResult junitXml.
      self message: 'écrit : ' , p]
  ]

  "--- surveillance : quand le code change (journal des modifications), le dernier lancement repart"
  toggleWatch [ watching ifTrue: [self stopWatch] ifFalse: [self startWatch]. self updateStatus ]
  startWatch [
    watching := true.
    watchVersion := CodeChanges live version.
    watchTimer := desktop every: 1000 do: [:tm | self checkWatch].
    watchTimer owner: window
  ]
  stopWatch [ watching := false. watchTimer isNil ifFalse: [watchTimer cancel. watchTimer := nil] ]
  checkWatch [
    | v |
    v := CodeChanges live version.
    (v ~= watchVersion and: [running not]) ifTrue: [
      watchVersion := v.
      TestCase forgetPragmas.
      self refreshTree.
      (lastSuite isNil or: [lastSuite == #all]) ifTrue: [self runAll] ifFalse: [self runSuite: lastSuite]]
  ]
]

"--- Browser : état du dernier lancement à côté des méthodes de test"
Browser extend [
  "classe vivante affichée (la cible est un miroir), nil pour un autre environnement"
  liveTargetClass [
    | c |
    c := self target.
    c isNil ifTrue: [^nil].
    (c isKindOf: Behavior) ifTrue: [^c].
    ^(c respondsTo: #reflectee) ifTrue: [c reflectee] ifFalse: [nil]
  ]
  selectorLabel: aSymbol [
    | r cls o |
    r := TestRunner last.
    cls := self liveTargetClass.
    (r isNil or: [cls isNil or: [(cls isKindOf: Behavior) not or: [(cls inheritsFrom: TestCase) not]]]) ifTrue: [
      ^(self withProvenance: aSymbol displayString of: aSymbol) , (self optimizedMark: aSymbol)].
    o := r outcomes detect: [:x | x className = cls name asString and: [x selector == aSymbol]] ifNone: [nil].
    ^o isNil ifTrue: [aSymbol displayString] ifFalse: [o statusMark , ' ' , aSymbol]
  ]
  canRunTests [
    | c |
    c := self liveTargetClass.
    ^c notNil and: [(c isKindOf: Behavior) and: [(c inheritsFrom: TestCase) and: [c isAbstract not]]]
  ]
  runTestsOfClass [ self canRunTests ifTrue: [TestRunnerTool openIn: desktop runClass: self liveTargetClass] ]
]

Eval [ Application register: TestRunnerTool ]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Application Array Behavior Block Browser BrowserLocation Character CodeChanges Constraint Debugger
  Desktop Dictionary Error FeatureRunner Fs Horizontal Input Label LispError LispSession LispSessionsTool
  LispTest LispTestRunner Object OrderedCollection ProgressBar ScenarioTest String TestCase TestResult
  TestRunner TestSuite TextEditor TextView ToolJob Tree TypeCoverage UserInterrupt Vertical Workspace
  WriteStream"
