"Débogueur du bureau. Une erreur non traitée dans un calcul d'outil (do-it du Workspace, ligne de
 l'Inspector, commande du Shell : ToolEval) ouvre une fenêtre sur la pile du processus de calcul,
 qui reste suspendu dans le handler (ses cadres restent vivants) : pile, source du cadre choisi avec
 la ligne courante sélectionnée, variables (receveur, arguments, temporaires ; Entrée = inspecter).
 Actions : Ctrl-G reprendre (exception reprenable), Ctrl-R redémarrer le cadre choisi, Échap ou
 fermeture de la fenêtre = abandonner (l'outil affiche l'erreur comme avant)."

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
  primRestart [ <primitive: 176> ^self error: 'cannot restart this context' ]
]

Exception extend [
  handlerContext [ ^handler ]
  "les cadres significatifs de la pile, du plus récent au plus ancien : sans la mécanique des
   exceptions, jusqu'au do-it"
  debugFrames [
    | c r |
    r := OrderedCollection new.
    c := signalCtx.
    [c notNil and: [c receiver == self]] whileTrue: [c := c sender].
    (c notNil and: [(#(#error: #doesNotUnderstand:) includes: c method selector) and: [c method methodClass == Object]])
      ifTrue: [c := c sender].
    [c notNil] whileTrue: [
      r add: c.
      c method selector == #doit ifTrue: [^r].
      c := c sender].
    ^r
  ]
  "redémarre aContext (un cadre de la pile de l'erreur) : les blocs ensure: au-dessus s'exécutent"
  restartFrom: aContext [
    handler isNil ifFalse: [handler basicAt: 3 put: false].
    self primContext runUnwindBlocksTo: aContext.
    aContext primRestart
  ]
]

Application subclass: Debugger [
  | window exception frames stackList sourceView varList action done analysis maps frameTypes |
  Enabled := true.
  Debugger class >> enabled [ ^Enabled ]
  Debugger class >> enabled: aBoolean [ Enabled := aBoolean ]
  Debugger class >> appName [ ^'Débogueur' ]
  Debugger class >> appDescription [ ^'pile, source et variables d''une erreur d''un calcul' ]
  Debugger class >> appCategory [ ^'Développement' ]
  Debugger class >> defineActions: a [
    super defineActions: a.
    (a name: #proceed label: 'Reprendre' do: [:d | d proceed]) category: 'Exécution'.
    (a name: #restart label: 'Redémarrer le cadre' do: [:d | d restart]) category: 'Exécution'.
    (a name: #abandon label: 'Abandonner' do: [:d | d abandon]) category: 'Exécution'.
    (a name: #inspectException label: 'Inspecter l''exception' do: [:d | Inspector inspect: d exception in: d desktop])
      category: 'Exécution'
  ]
  Debugger class >> defineKeys: k [
    super defineKeys: k.
    #(#('Ctrl-G' #proceed) #('Ctrl-R' #restart) #('Escape' #abandon)) do: [:p | k bind: (p at: 1) to: (p at: 2)]
  ]
  "appelé par le handler d'erreur d'un outil, dans le processus de calcul : ouvre le débogueur si le
   bureau tourne, attend le choix ; ne revient que pour abandonner (#abandon)"
  Debugger class >> handle: anException [
    | d |
    (Enabled and: [Desktop current notNil and: [Desktop current isUIProcess not]]) ifFalse: [^#abandon].
    d := self new setException: anException desktop: Desktop current.
    ^d run
  ]
  setException: anException desktop: aDesktop [
    exception := anException.
    "rattaché au bureau à l'ouverture de la fenêtre (processus de l'interface)"
    desktop := aDesktop.
    frames := anException debugFrames.
    done := Semaphore new
  ]
  exception [ ^exception ]
  frames [ ^frames ]
  window [ ^window ]
  stackList [ ^stackList ]
  sourceView [ ^sourceView ]
  varList [ ^varList ]
  selectedFrame [ ^stackList selectedItem ]
  analysis [ ^analysis ]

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

  run [
    self attachTo: desktop.
    self sync: [self open].
    [done wait] ifCurtailed: [desktop defer: [desktop close: window]].
    desktop syncUI: [desktop close: window].
    action == #proceed ifTrue: [^exception resume: nil].
    (action isKindOf: Context) ifTrue: [^exception restartFrom: action].
    ^#abandon
  ]
  "--- choix (dans l'interface)"
  finish: anAction [ action isNil ifTrue: [action := anAction. done signal] ]
  proceed [
    exception isResumable ifFalse: [^desktop message: 'Cette exception ne peut pas être reprise'].
    self finish: #proceed
  ]
  restart [
    | f |
    f := self selectedFrame.
    f isNil ifTrue: [^self].
    self finish: f
  ]
  abandon [ self finish: #abandon ]

  "--- fenêtre"
  open [
    | bottom split |
    self attachTo: desktop.
    stackList := ListView new.
    stackList displayBlock: [:c | c label].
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
    bottom := SplitView horizontal: (Array with: sourceView with: varList).
    bottom weights: #(3 2).
    split := SplitView vertical: (Array with: analysis with: stackList with: bottom).
    split weights: #(-1 1 2).
    window := self open: split title: 'Débogueur : ' , exception messageText.
    window onClose: [:w | self finish: #abandon].
    window menuBlock: [self contextMenuEntries].
    stackList items: frames.
    analysis text: ([self typeAnalysis] on: Error do: [:e | '']).
    frames isEmpty ifFalse: [stackList selection: 1].
    window focusView: stackList
  ]
  showFrame: aContext [
    | line |
    aContext isNil ifTrue: [^self].
    sourceView text: aContext sourceString.
    line := aContext currentLine.
    (line between: 1 and: sourceView lineCount) ifTrue: [
      sourceView row: line - 1 col: 0.
      sourceView startSelection.
      sourceView row: line - 1 col: (sourceView lines at: line) size].
    self noteFrameTypes: aContext.
    varList items: aContext variables
  ]
]
