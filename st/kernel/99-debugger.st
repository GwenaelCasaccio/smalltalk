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

Object subclass: Debugger [
  | desktop window exception frames stackList sourceView varList action done |
  Enabled := true.
  Debugger class >> enabled [ ^Enabled ]
  Debugger class >> enabled: aBoolean [ Enabled := aBoolean ]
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

  run [
    desktop sync: [self open].
    [done wait] ifCurtailed: [desktop defer: [desktop close: window]].
    desktop sync: [desktop close: window].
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
    stackList := ListView new.
    stackList displayBlock: [:c | c label].
    stackList onSelect: [:c | self showFrame: c].
    sourceView := TextView new.
    sourceView readOnly: true.
    sourceView highlight: true.
    varList := ListView new.
    varList displayBlock: [:a | a key , ' = ' , (ToolEval print: a value max: 60)].
    varList onOpen: [:a | Inspector inspect: a value in: desktop].
    bottom := SplitView horizontal: (Array with: sourceView with: varList).
    bottom weights: #(3 2).
    split := SplitView vertical: (Array with: stackList with: bottom).
    split weights: #(1 2).
    window := desktop open: split title: 'Débogueur : ' , exception messageText.
    window onKey: [:ev | self handleKey: ev].
    window onClose: [:w | self finish: #abandon].
    window menuBlock: [{
      'Reprendre (Ctrl-G)' -> [self proceed].
      'Redémarrer le cadre (Ctrl-R)' -> [self restart].
      'Abandonner (Échap)' -> [self abandon].
      'Inspecter l''exception' -> [Inspector inspect: exception in: desktop]}].
    stackList items: frames.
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
    varList items: aContext variables
  ]
  handleKey: ev [
    | c |
    c := Key code: ev.
    (Key ctrl: ev) ifTrue: [
      c = 103 ifTrue: [self proceed. ^true].
      c = 114 ifTrue: [self restart. ^true]].
    c = Key escape ifTrue: [self abandon. ^true].
    ^false
  ]
]
