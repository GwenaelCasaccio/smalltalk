"Débogueur du bureau. Une erreur non traitée dans un calcul d'outil (do-it du Workspace, ligne de
 l'Inspector, commande du Shell : ToolEval), un halt, ou « Déboguer » du Workspace (Alt-D : le do-it
 démarre arrêté à sa première ligne) ouvrent une fenêtre sur la pile du processus de calcul, qui
 reste arrêté (ses cadres restent vivants) : pile, source du cadre choisi avec sa ligne,
 variables (Entrée = inspecter), ligne d'évaluation dans le cadre choisi (self, arguments et
 temporaires, du cadre et des cadres englobants d'un bloc ; une affectation change le cadre).
 Pas à pas (une ligne de source à la fois ; touches actives hors de la ligne d'évaluation) :
 s / F7 entrer, n passer, f sortir du cadre choisi, t jusqu'à la ligne du curseur (dans la source
 du cadre choisi), c / F5 / Ctrl-G continuer, r / Ctrl-R redémarrer le cadre choisi (arrêt à sa
 première ligne), Échap abandonner (le calcul s'arrête : DebugAbandon). Depuis une erreur : une
 exception reprenable est reprise et le pas à pas continue après elle ; sinon le cadre est
 redémarré. Mécanique : 59-step.lisp (un processus suivi à la fois), DebugSession."

CompiledMethod extend [
  lines [ ^lines ]
  tempNames [ ^tempNames ]
  "ligne (relative à l'en-tête de la méthode englobante) du bytecode en position pos, 0 si inconnue"
  lineAt: pos [
    | best |
    best := 0.
    lines isNil ifTrue: [^0].
    1 to: lines size by: 2 do: [:i | (lines at: i) <= pos ifTrue: [best := lines at: i + 1]].
    ^best
  ]
]

Context extend [
  pc [ ^pc ]
  outer [ ^outer ]
  tempAt: i [ ^self basicAt: i ]
  tempAt: i put: v [ ^self basicAt: i put: v ]
  isBlockContext [ ^method selector isNil ]
  "le contexte de la méthode qui contient ce bloc (lui-même pour une méthode)"
  homeContext [
    | c |
    c := self.
    [c isBlockContext and: [c outer notNil]] whileTrue: [c := c outer].
    ^c
  ]
  "ligne courante dans la source de la méthode englobante (0 si inconnue)"
  currentLine [ ^method lineAt: pc - 1 ]
  sourceString [ ^self homeContext method sourceString ]
  "receveur, arguments et temporaires : Associations nom -> valeur"
  variables [
    | r names n |
    r := OrderedCollection new.
    r add: 'self' -> receiver.
    names := method tempNames.
    n := method numArgs + method numTemps.
    1 to: n do: [:i | | nm |
      nm := (names notNil and: [i <= names size]) ifTrue: [names at: i] ifFalse: [nil].
      r add: (nm isNil ifTrue: ['t', i printString] ifFalse: [nm]) -> (self tempAt: i)].
    ^r
  ]
  "Classe>>sélecteur (bloc dans Classe>>sélecteur)"
  label [
    | home owner |
    home := self homeContext.
    owner := home method methodClass.
    ^(self isBlockContext ifTrue: ['[] dans '] ifFalse: ['']) ,
      (owner isNil ifTrue: ['?'] ifFalse: [owner printString]) , '>>' ,
      (home method selector isNil ifTrue: ['?'] ifFalse: [home method selector])
  ]
  "reprend le contexte depuis le début (temporaires remis à nil) ; les contextes au-dessus sont
   abandonnés (leurs blocs ensure: ont été exécutés par l'appelant)"
  "la primitive de redémarrage est-elle permise au processus actif ? (dans un vat léger : seulement
   au code de l'hôte sous un grant: qui permet #processes)"
  canBeRestarted [ ^Processor activeProcess vat isNil or: [Capability isGranted: #processes] ]
  primRestart [ ^self primRestart: StructureMirror system ]
  primRestart: aMirror [
    <primitive: #contextRestart>
    (StructureMirror mirror: aMirror allows: self method methodClass) ifFalse: [^StructureMirror denied: self].
    ^self error: 'cannot restart this context'
  ]
]

Exception extend [
  handlerContext [ ^handler ]
  "les cadres significatifs de la pile, du plus récent au plus ancien : sans la mécanique des
   exceptions, jusqu'au do-it"
  debugFrames [
    | c r |
    r := OrderedCollection new.
    "activations optimisées (JIT adaptatif) : le débogueur voit les méthodes d'origine"
    Deoptimizer deoptimizeChainFrom: signalCtx.
    c := signalCtx.
    [c notNil and: [c receiver == self]] whileTrue: [c := c sender].
    (c notNil and: [(#(#error: #doesNotUnderstand: #halt) includes: c method selector) and: [c method methodClass == Object]])
      ifTrue: [c := c sender].
    [c notNil] whileTrue: [
      r add: c.
      c method selector == #doit ifTrue: [^r].
      c := c sender].
    ^r
  ]
  "redémarre aContext (un cadre de la pile de l'erreur) : les blocs ensure: au-dessus s'exécutent"
  restartFrom: aContext [
    "vérifié avant de dérouler la pile : une primitive refusée après le déroulement laisserait le
     calcul sur des cadres abandonnés (dans un vat léger, il bouclait jusqu'à remplir le tas)"
    aContext canBeRestarted ifFalse: [^VatError signal: 'cannot restart a frame in a vat'].
    handler isNil ifFalse: [handler basicAt: 3 put: false].
    ^(ContextMirror on: aContext) restartFrom: self primContext
  ]
]

Error subclass: DebugAbandon [ description [ ^'débogage abandonné' ] ]

"halt : arrêt dans le débogueur (reprenable : le pas à pas continue après lui) ; sans débogueur
 (pas de bureau, ou dans le processus de l'interface) : l'erreur d'avant"
Exception subclass: Halt [
  description [ ^'halt' ]
  isResumable [ ^true ]
  defaultAction [
    Debugger canDebug ifFalse: [^self error: 'halt called'].
    (Debugger handle: self) == #abandon ifTrue: [^DebugAbandon new signal].
    ^nil
  ]
]
Object extend [ halt [ ^Halt new signal ] ]

"pas à pas : primitives de 59-step.lisp ; évaluation dans un cadre"
Object subclass: DebugSession [
  DebugSession class >> primStopBlock: aBlock [ <primitive: #debugSessionStopBlock> ^nil ]
  "les deux échouent tant que l'invariant #noStepping tient (chemins chauds spécialisés sans pas à
   pas, 17-invariants.lisp) : il est rompu, puis la primitive rappelée"
  DebugSession class >> primStep: mode context: ctx floor: floorCtx flags: f [
    <primitive: #debugSessionStepContextFloor>
    (RuntimeInvariant holds: #noStepping) ifTrue: [
      (RuntimeInvariant named: #noStepping) break: 'débogueur : pas à pas'.
      ^self primStep: mode context: ctx floor: floorCtx flags: f].
    ^false
  ]
  DebugSession class >> primRunTo: line method: aMethod floor: floorCtx [
    <primitive: #debugSessionRunToMethodFloor>
    (RuntimeInvariant holds: #noStepping) ifTrue: [
      (RuntimeInvariant named: #noStepping) break: 'débogueur : exécuter jusqu''à une ligne'.
      ^self primRunTo: line method: aMethod floor: floorCtx].
    ^false
  ]
  DebugSession class >> primStopContext [ <primitive: #debugSessionStopContext> ^nil ]
  DebugSession class >> primStepOff [ <primitive: #debugSessionStepOff> ^0 ]
  "bloc injecté dans le processus arrêté (son débogueur attend la commande suivante)"
  DebugSession class >> install [ self primStopBlock: [DebugSession stopped] ]
  DebugSession class >> stopped [
    | d |
    d := Processor activeProcess environment at: #debugger ifAbsent: [nil].
    d isNil ifTrue: [^nil].
    ^d stoppedAt: self primStopContext
  ]
  "variables visibles depuis un cadre : {nom. contexte. rang} (le cadre, puis les cadres
   englobants d'un bloc ; un nom déjà vu masque le suivant)"
  DebugSession class >> bindingsOf: aContext [
    | r seen c names n |
    r := OrderedCollection new.
    seen := Set new.
    c := aContext.
    [c notNil] whileTrue: [
      names := c method tempNames.
      n := c method numArgs + c method numTemps.
      1 to: n do: [:i | | nm |
        nm := (names notNil and: [i <= names size]) ifTrue: [names at: i] ifFalse: ['t' , i printString].
        (seen includes: nm) ifFalse: [seen add: nm. r add: {nm. c. i}]].
      c := c isBlockContext ifTrue: [c outer] ifFalse: [nil]].
    ^r
  ]
  "évalue aString dans aContext : self = son receveur, ses variables lisibles et modifiables
   (une affectation change le cadre) ; rend #(réussi valeur sortie), comme ToolEval"
  DebugSession class >> evaluate: aString in: aContext [
    | binds vals code r ok out |
    binds := self bindingsOf: aContext.
    vals := (binds collect: [:b | (b at: 2) tempAt: (b at: 3)]) asArray.
    code := WriteStream on: (String new: aString size + 200).
    code nextPutAll: '| zzDebugVals zzDebugResult'.
    binds do: [:b | code space; nextPutAll: (b at: 1)].
    code nextPutAll: ' | zzDebugVals := Processor activeProcess environment at: #debugValues. '.
    binds doWithIndex: [:b :i | code nextPutAll: (b at: 1); nextPutAll: ' := zzDebugVals at: '; print: i; nextPutAll: '. '].
    code nextPutAll: 'zzDebugResult := ['; nextPutAll: aString; nextPutAll: (String with: (Character value: 10)); nextPutAll: '] value. '.
    binds doWithIndex: [:b :i | code nextPutAll: 'zzDebugVals at: '; print: i; nextPutAll: ' put: '; nextPutAll: (b at: 1); nextPutAll: '. '].
    code nextPutAll: 'zzDebugResult'.
    Processor activeProcess environment at: #debugValues put: vals copy.
    ok := true.
    out := Transcript capture: [
      r := [Compiler evaluate: code contents for: aContext receiver] on: Error do: [:e | ok := false. e messageText]].
    ok ifTrue: [| now |
      now := Processor activeProcess environment at: #debugValues.
      binds doWithIndex: [:b :i | (now at: i) == (vals at: i) ifFalse: [(b at: 2) tempAt: (b at: 3) put: (now at: i)]]].
    ^Array with: ok with: r with: out withoutAnsi
  ]
]
Eval [ DebugSession install ]

Application subclass: Debugger [
  | window exception frames stackList sourceView varList action done analysis maps frameTypes
    debugged floor waiting stopped closed input results lastValue timer |
  Enabled := true.
  Debugger class >> enabled [ ^Enabled ]
  Debugger class >> enabled: aBoolean [ Enabled := aBoolean ]
  Debugger class >> appName [ ^'Débogueur' ]
  Debugger class >> appDescription [ ^'pile, source et variables d''un calcul arrêté ; pas à pas, évaluation' ]
  Debugger class >> appCategory [ ^'Développement' ]
  Debugger class >> defineActions: a [
    | when |
    super defineActions: a.
    when := [:d | d isWaiting].
    #(#(#stepInto 'Entrer (pas à pas)') #(#stepOver 'Passer') #(#stepOut 'Sortir du cadre')
      #(#runToCursor 'Jusqu''au curseur') #(#proceed 'Continuer') #(#restart 'Redémarrer le cadre'))
      do: [:p | ((a name: (p at: 1) label: (p at: 2) do: [:d | d perform: (p at: 1)]) category: 'Exécution'; yourself) enabled: when].
    (a name: #abandon label: 'Abandonner' do: [:d | d abandon]) category: 'Exécution'.
    ((a name: #contractsRestart label: 'Vérifier les contrats et redémarrer' do: [:d | d contractsRestart]) category: 'Exécution'; yourself)
      enabled: when.
    (a name: #evaluateFocus label: 'Évaluer dans le cadre…' do: [:d | d window focusView: d input]) category: 'Exécution'.
    ((a name: #inspectResult label: 'Inspecter le résultat' do: [:d | d inspectResult]) category: 'Exécution'; yourself)
      enabled: [:d | d lastValue notNil].
    ((a name: #inspectException label: 'Inspecter l''exception' do: [:d | Inspector inspect: d exception in: d desktop])
      category: 'Exécution'; yourself) enabled: [:d | d exception notNil].
    "lettres : seulement hors de la ligne d'évaluation"
    #(#(#keyInto #stepInto) #(#keyOver #stepOver) #(#keyOut #stepOut) #(#keyCursor #runToCursor) #(#keyProceed #proceed) #(#keyRestart #restart))
      do: [:p | ((a name: (p at: 1) label: '' do: [:d | d perform: (p at: 2)]) category: #hidden; yourself)
        enabled: [:d | d isWaiting and: [d window focusView ~~ d input]]]
  ]
  Debugger class >> defineKeys: k [
    super defineKeys: k.
    #(#('Ctrl-G' #proceed) #('Ctrl-R' #restart) #('Escape' #abandon) #('F5' #proceed) #('F7' #stepInto)
      #('s' #keyInto) #('n' #keyOver) #('f' #keyOut) #('t' #keyCursor) #('c' #keyProceed) #('r' #keyRestart)
      #('Alt-I' #inspectResult))
      do: [:p | k bind: (p at: 1) to: (p at: 2)]
  ]
  "un débogueur est possible : le bureau tourne et l'on n'est pas dans son interface"
  Debugger class >> canDebug [ ^Enabled and: [Desktop current notNil and: [Desktop current isUIProcess not]] ]
  "débogueur du processus actif (le même pour tout un calcul : un pas à pas, puis une erreur…)"
  Debugger class >> forActiveProcess [
    | d env |
    env := Processor activeProcess environment.
    d := env at: #debugger ifAbsent: [nil].
    (d isNil or: [d isClosed]) ifTrue: [
      d := self new setDesktop: Desktop current process: Processor activeProcess.
      env at: #debugger put: d].
    ^d
  ]
  "appelé par le handler d'erreur d'un outil (ou par Halt), dans le processus de calcul : ouvre le
   débogueur si le bureau tourne, attend le choix ; ne revient que pour abandonner (#abandon)"
  Debugger class >> handle: anException [
    | d |
    (anException isKindOf: DebugAbandon) ifTrue: [^#abandon].
    self canDebug ifFalse: [^#abandon].
    d := self forActiveProcess.
    d setException: anException.
    ^d run
  ]
  "Déboguer : aBlock démarre arrêté à sa première ligne ; rend sa valeur"
  Debugger class >> debug: aBlock [
    | d home r |
    self canDebug ifFalse: [^aBlock value].
    d := self forActiveProcess.
    d setFloor: self primContext.
    home := (aBlock instVarAt: 1) homeContext method.
    DebugSession primRunTo: (aBlock method lineAt: 0) method: home floor: self primContext.
    "appel direct (ce cadre est le plancher : la pile montrée s'arrête au bloc) ; abandon : la
     fenêtre est fermée avant DebugAbandon ; erreur : par le débogueur de l'erreur"
    r := aBlock value.
    d sessionEnded.
    ^r
  ]
  setDesktop: aDesktop process: aProcess [
    "rattaché au bureau à l'ouverture de la fenêtre (processus de l'interface)"
    desktop := aDesktop.
    debugged := aProcess.
    done := Semaphore new.
    waiting := false. closed := false. stopped := false
  ]
  setFloor: aContext [ floor := aContext ]
  "ancienne forme (tests)"
  setException: anException desktop: aDesktop [
    self setDesktop: aDesktop process: Processor activeProcess.
    ^self setException: anException
  ]
  setException: anException [
    exception := anException.
    frames := anException debugFrames.
    stopped := false.
    floor := frames isEmpty ifTrue: [nil] ifFalse: [frames last sender ifNil: [frames last]]
  ]
  exception [ ^exception ]
  frames [ ^frames ]
  window [ ^window ]
  stackList [ ^stackList ]
  sourceView [ ^sourceView ]
  varList [ ^varList ]
  input [ ^input ]
  results [ ^results ]
  lastValue [ ^lastValue ]
  selectedFrame [ ^stackList isNil ifTrue: [nil] ifFalse: [stackList selectedItem] ]
  analysis [ ^analysis ]
  isWaiting [ ^waiting == true ]
  isClosed [ ^closed == true ]
  isStopped [ ^stopped == true ]

  "--- types : carte du source d'un cadre (méthode englobante ; do-it), gardée par méthode"
  typeMapFor: aContext [
    | home m src map |
    aContext isNil ifTrue: [^nil].
    home := aContext homeContext.
    m := home method.
    maps isNil ifTrue: [maps := IdentityDictionary new].
    ^maps at: m ifAbsent: [
      src := m sourceString.
      map := (src isNil or: [m methodClass isNil]) ifTrue: [nil] ifFalse: [
        [| t |
         t := TypeChecker typeMapOf: src in: m methodClass.
         (t spans isEmpty and: [t problems notEmpty and: [(t problems first message startsWith: 'syntaxe')]]) ifTrue: [
           t := TypeChecker typeMapOfDoIt: src receiver: home receiver values: nil].
         t] on: Error do: [:e | nil]].
      maps at: m put: map.
      map]
  ]
  "ce que le vérificateur disait de l'erreur, à la ligne du premier cadre"
  typeAnalysis [
    | f map line sel p sp recv ps |
    frames isEmpty ifTrue: [^''].
    f := frames first.
    map := self typeMapFor: f.
    map isNil ifTrue: [^'Types : pas de source'].
    line := f currentLine.
    (exception isKindOf: MessageNotUnderstood) ifTrue: [
      sel := exception message selector asString.
      p := map problems detect: [:x | x line = line and: [(x message indexOfSubstring: '#' , sel) > 0]] ifNone: [nil].
      p notNil ifTrue: [^'Types : prévu par le vérificateur — ' , p message].
      sp := map spans detect: [:x | x kind == #send and: [x name = sel and: [x line = line]]] ifNone: [nil].
      sp isNil ifFalse: [
        recv := nil.
        map spans do: [:x | (x start = sp start and: [x size < sp size and: [recv isNil or: [x size > recv size]]]) ifTrue: [recv := x]]].
      ^'Types : non prévu' , (recv isNil ifTrue: [''] ifFalse: [' — receveur ' , recv describe])].
    ps := map problems select: [:x | x line = line].
    ps isEmpty ifTrue: [^'Types : rien de signalé à cette ligne'].
    ^'Types : ligne ' , line printString , ' : ' , ps first message
  ]
  "variable du cadre : valeur, type statique (déclaré ou inféré) et ⚠ si la valeur ne le respecte pas"
  variableLabel: anAssociation [
    | s t v cls ok |
    v := anAssociation value.
    s := anAssociation key , ' = ' , (ToolEval print: v max: 60).
    t := frameTypes isNil ifTrue: [nil] ifFalse: [frameTypes at: anAssociation key ifAbsent: [nil]].
    (t isNil or: [t isAny]) ifTrue: [^s].
    cls := frameTypes at: #class ifAbsent: [nil].
    ok := [TypeEnvironment standard isAssignable: (TyType ofValue: v) to: t
            in: (TyContext selfType: (TyRef name: (cls isNil ifTrue: ['Object'] ifFalse: [cls instanceClass name asString]) args: #()) params: #())]
          on: Error do: [:e | true].
    ^s , '  : ' , t printString , (ok ifTrue: [''] ifFalse: [' ⚠ valeur ' , (TyType ofValue: v) printString])
  ]
  noteFrameTypes: aContext [
    | map |
    frameTypes := Dictionary new.
    map := self typeMapFor: aContext.
    frameTypes at: #class put: aContext homeContext method methodClass.
    map isNil ifTrue: [^self].
    map declarations do: [:sp | frameTypes at: sp name put: sp type]
  ]

  "--- dans le processus débogué"
  "erreur (ou halt)"
  run [
    | a |
    self attachTo: desktop.
    self sync: [window isNil ifTrue: [self open] ifFalse: [self refresh]].
    a := self waitAction.
    a == #proceed ifTrue: [self close. ^self resumeException].
    (a isKindOf: Array) ifTrue: [^self resumeStepping: a].
    self close.
    ^#abandon
  ]
  "pas à pas depuis l'erreur : reprise si elle est reprenable, sinon le cadre est redémarré"
  resumeStepping: a [
    | frame |
    frame := (a at: 3) ifNil: [frames isEmpty ifTrue: [nil] ifFalse: [frames first]].
    frame isNil ifTrue: [self close. ^#abandon].
    self running.
    ((a at: 1) == #restart or: [exception isResumable not]) ifTrue: [
      DebugSession primStep: 1 context: frame floor: floor flags: 3.
      ^exception restartFrom: frame].
    (a at: 1) == #runTo
      ifTrue: [DebugSession primRunTo: (a at: 4) method: (a at: 2) floor: floor]
      ifFalse: [DebugSession primStep: (a at: 2) context: frame floor: floor flags: 1].
    ^self resumeException
  ]
  "reprise : par le gestionnaire (on:do: d'un outil) ; sans gestionnaire (Halt : defaultAction),
   en rendant la main à defaultAction"
  resumeException [
    exception handlerContext isNil ifTrue: [^#proceed].
    ^exception resume: nil
  ]
  "arrêt du pas à pas (bloc injecté au-dessus de aContext)"
  stoppedAt: aContext [
    | a frame |
    self isClosed ifTrue: [^nil].
    exception := nil.
    stopped := true.
    frames := self framesFrom: aContext.
    self attachTo: desktop.
    self sync: [window isNil ifTrue: [self open] ifFalse: [self refresh]].
    a := self waitAction.
    stopped := false.
    a == #proceed ifTrue: [self close. ^nil].
    a == #abandon ifTrue: [self close. ^DebugAbandon new signal].
    frame := a at: 3.
    self running.
    (a at: 1) == #restart ifTrue: [
      "(vérifié avant de dérouler la pile : par le miroir du cadre)"
      (ContextMirror on: frame) canRestart ifFalse: [self close. ^VatError signal: 'cannot restart a frame in a vat'].
      DebugSession primStep: 1 context: frame floor: floor flags: 3.
      ^(ContextMirror on: frame) restartFrom: self primContext].
    (a at: 1) == #runTo ifTrue: [^DebugSession primRunTo: (a at: 4) method: (a at: 2) floor: floor].
    ^DebugSession primStep: (a at: 2) context: frame floor: floor flags: 1
  ]
  "le calcul de Déboguer est fini"
  sessionEnded [ DebugSession primStepOff. self close ]
  framesFrom: aContext [
    | r c |
    r := OrderedCollection new.
    Deoptimizer deoptimizeChainFrom: aContext.
    c := aContext.
    [c notNil and: [c ~~ floor]] whileTrue: [r add: c. c := c sender].
    ^r
  ]
  waitAction [
    action := nil.
    waiting := true.
    done wait.
    waiting := false.
    ^action
  ]
  running [ self post: [self showRunning] ]
  close [
    closed := true.
    window isNil ifFalse: [| w | w := window. desktop syncUI: [desktop close: w]].
    Processor activeProcess environment removeKey: #debugger ifAbsent: [nil]
  ]

  "--- choix (dans l'interface)"
  finish: anAction [ (waiting and: [action isNil]) ifTrue: [action := anAction. done signal] ]
  proceed [
    (exception notNil and: [exception isResumable not]) ifTrue: [^desktop message: 'Cette exception ne peut pas être reprise'].
    self finish: #proceed
  ]
  step: mode [ self finish: {#step. mode. self selectedFrame} ]
  stepInto [ self step: 1 ]
  stepOver [ self step: 2 ]
  stepOut [ self step: 3 ]
  runToCursor [
    | f |
    f := self selectedFrame.
    f isNil ifTrue: [^self].
    self finish: {#runTo. f homeContext method. f. sourceView row + 1}
  ]
  restart [
    | f |
    f := self selectedFrame.
    f isNil ifTrue: [^self].
    self finish: {#restart. 1. f}
  ]
  "--- contrats depuis le débogueur (épique #258, étape 8) : les contrats des types (TypeContracts)
   de la classe de la méthode du cadre choisi sont activés, puis l'appelant de ce cadre redémarre :
   l'appel refait passe par la méthode gardée (un argument contraire désigne l'appelant, un résultat
   contraire la méthode). Rend {classe. cadre à redémarrer}, nil pour un do-it."
  Debugger class >> contractsTargetOf: aFrame [
    | c s |
    aFrame isNil ifTrue: [^nil].
    c := aFrame homeContext method methodClass.
    (c isNil or: [c instanceClass == UndefinedObject]) ifTrue: [^nil].
    s := aFrame sender.
    ^{c instanceClass. (s isNil or: [s homeContext method methodClass isNil]) ifTrue: [aFrame] ifFalse: [s]}
  ]
  contractsRestart [
    | t |
    t := self class contractsTargetOf: self selectedFrame.
    t isNil ifTrue: [^desktop message: 'Pas de classe pour ce cadre'].
    TypeContracts enableClass: (t at: 1).
    desktop message: 'Contrats de ' , (t at: 1) name , ' activés'.
    self finish: {#restart. 1. t at: 2}
  ]
  abandon [
    waiting ifTrue: [^self finish: #abandon].
    "rien n'attend (calcul en cours) : la fenêtre se ferme, le calcul continue sans débogueur"
    closed := true.
    DebugSession primStepOff.
    window isNil ifFalse: [desktop close: window]
  ]
  "évaluation dans le cadre choisi (calcul à part : le processus débogué reste arrêté)"
  evaluate: aString [
    | f |
    f := self selectedFrame.
    f isNil ifTrue: [^desktop message: 'Pas de cadre'].
    ToolJob run: [DebugSession evaluate: aString in: f] in: desktop then: [:r |
      results appendLine: '> ' , aString.
      (r at: 3) isEmpty ifFalse: [results appendLine: (r at: 3)].
      (r at: 1)
        ifTrue: [lastValue := r at: 2. results appendLine: (ToolEval print: (r at: 2) max: 2000)]
        ifFalse: [results appendLine: 'Erreur : ' , (r at: 2)].
      results keepLast: 300.
      self showFrame: f]
  ]
  inspectResult [ lastValue isNil ifFalse: [Inspector inspect: lastValue in: desktop] ]

  "--- fenêtre"
  open [
    | bottom split |
    self attachTo: desktop.
    stackList := ListView new.
    stackList displayBlock: [:c | c label , ' ligne ' , (self lineOf: c) printString].
    stackList onSelect: [:c | self showFrame: c].
    sourceView := TextView new.
    sourceView readOnly: true.
    sourceView highlight: true.
    varList := ListView new.
    varList displayBlock: [:a | self variableLabel: a].
    sourceView typeSource: [:v | self typeMapFor: self selectedFrame].
    analysis := Label text: ''.
    analysis attr: Theme current accent.
    varList onOpen: [:a | Inspector inspect: a value in: desktop].
    results := TextView new.
    results readOnly: true.
    input := LineInput new.
    input onAccept: [:src | self evaluate: src].
    bottom := SplitView horizontal: (Array with: sourceView with: varList).
    bottom weights: #(3 2).
    split := SplitView vertical: {analysis. stackList. bottom. results. input}.
    split weights: #(-1 2 3 -2 -1).
    window := self open: split title: 'Débogueur'.
    window onClose: [:w | closed := true. self finish: #abandon. waiting ifFalse: [DebugSession primStepOff]].
    window menuBlock: [self contextMenuEntries].
    "calcul fini sans nouvel arrêt (pas à pas sorti du calcul, ou continué) : la fenêtre se ferme"
    (desktop isRunning and: [debugged notNil]) ifTrue: [
      timer := desktop every: 300 do: [:t | (window notNil and: [debugged isTerminated]) ifTrue: [closed := true. desktop close: window]].
      timer quiet; owner: window].
    self refresh.
    window focusView: stackList
  ]
  refresh [
    window title: (exception isNil
      ifTrue: ['Débogueur (pas à pas)']
      ifFalse: ['Débogueur : ' , exception messageText]).
    stackList items: frames.
    analysis text: (exception isNil
      ifTrue: [frames isEmpty ifTrue: [''] ifFalse: ['Arrêté : ' , frames first label , ' ligne ' , (self lineOf: frames first) printString ,
        ' — s entrer · n passer · f sortir · t curseur · c continuer · r redémarrer']]
      ifFalse: [[self typeAnalysis] on: Error do: [:e | '']]).
    "la sélection vaut souvent déjà 1 (arrêt suivant du pas à pas) : selection: ne préviendrait
     pas onSelect, la source et les variables resteraient celles de l'arrêt précédent"
    frames isEmpty ifFalse: [stackList selectSilently: 1. self showFrame: frames first]
  ]
  showRunning [
    window isNil ifTrue: [^self].
    analysis text: 'En cours…'
  ]
  "ligne du cadre : pour le cadre arrêté du pas à pas, celle du prochain bytecode"
  lineOf: aContext [
    (stopped and: [frames notEmpty and: [aContext == frames first]]) ifTrue: [^aContext method lineAt: aContext pc].
    ^aContext currentLine
  ]
  showFrame: aContext [
    | line |
    aContext isNil ifTrue: [^self].
    sourceView text: aContext sourceString.
    line := self lineOf: aContext.
    (line between: 1 and: sourceView lineCount) ifTrue: [
      sourceView row: line - 1 col: 0.
      sourceView startSelection.
      sourceView row: line - 1 col: (sourceView lines at: line) size].
    self noteFrameTypes: aContext.
    varList items: (self variablesOf: aContext) asArray
  ]
  "variables montrées pour un cadre (Associations nom -> valeur) : self, temporaires du cadre puis
   de ses cadres englobants (un bloc voit ceux de sa méthode ; un nom masque le suivant), variables
   d'instance du receveur, puis variables de la session (globales en minuscules, ex. c := … dans un
   Workspace) que le code de la méthode englobante et de ses blocs utilise"
  variablesOf: aContext [
    | r seen cls rcv |
    r := OrderedCollection new.
    seen := Set new.
    rcv := aContext receiver.
    r add: 'self' -> rcv.
    seen add: 'self'.
    (DebugSession bindingsOf: aContext) do: [:b |
      seen add: (b at: 1).
      r add: (b at: 1) -> ((b at: 2) tempAt: (b at: 3))].
    "receveur ordinaire seulement : un mandataire sans superclasse (Mock, DbStub, FarRef…)
     transmettrait les messages qu'on lui envoie ; côté classe, les champs de Class sont du bruit"
    cls := aContext homeContext method methodClass.
    (cls notNil and: [cls isMeta not and: [cls == Object or: [cls inheritsFrom: Object]]]) ifTrue: [
      rcv class allInstVarNames doWithIndex: [:nm :i |
        (seen includes: nm) ifFalse: [seen add: nm. r add: nm -> (rcv instVarAt: i)]]].
    (self sessionGlobalsOf: aContext homeContext method) do: [:a | | nm |
      nm := a key asString.
      (seen includes: nm) ifFalse: [seen add: nm. r add: nm -> a value]].
    ^r
  ]
  "Associations des globales en minuscules citées par aMethod et ses blocs, dans l'ordre"
  sessionGlobalsOf: aMethod [
    | r todo |
    r := OrderedCollection new.
    todo := OrderedCollection with: aMethod.
    [todo isEmpty] whileFalse: [| m |
      m := todo removeFirst.
      m literals isNil ifFalse: [
        m literals do: [:l |
          (l isKindOf: CompiledMethod) ifTrue: [todo add: l].
          ((l isKindOf: Association) and: [l key isString and: [l key notEmpty and: [l key first isLowercase and: [(r anySatisfy: [:x | x == l]) not]]]])
            ifTrue: [r add: l]]]].
    ^r
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Application Array Association Capability Character CompiledMethod Compiler Context ContextMirror
  Deoptimizer Desktop Dictionary Error Exception IdentityDictionary Inspector Label LineInput ListView
  MessageNotUnderstood Object OrderedCollection Processor RuntimeInvariant Semaphore Set SplitView String
  StructureMirror TextView Theme ToolEval ToolJob Transcript TyContext TyRef TyType TypeChecker TypeContracts
  TypeEnvironment UndefinedObject VatError WriteStream"
