"Noyau : outils du bureau — Workspace, Transcript, Inspector, Browser (navigateur de classes),
 MethodList (senders / implementors), ShellTool (shells multiples). Chaque outil ouvre une fenêtre
 avec Desktop>>open:title: ; ils sont enregistrés dans le menu principal (Desktop registerTool:)."

String extend [
  "sans les séquences d'échappement ANSI : CSI (ESC [ … final) et OSC (ESC ] … BEL ou ESC \\ :
   liens OSC 8, titres)"
  withoutAnsi [
    | s i n c d |
    (self indexOf: (Character value: 27)) = 0 ifTrue: [^self].
    s := WriteStream on: (String new: self size).
    i := 1. n := self size.
    [i <= n] whileTrue: [
      c := self at: i.
      d := i < n ifTrue: [self at: i + 1] ifFalse: [nil].
      (c value = 27 and: [d = $[])
        ifTrue: [
          i := i + 2.
          [i <= n and: [((self at: i) value between: 64 and: 126) not]] whileTrue: [i := i + 1].
          i := i + 1]
        ifFalse: [
          (c value = 27 and: [d = $]])
            ifTrue: [
              i := i + 2.
              [i <= n and: [(self at: i) value ~= 7 and: [((self at: i) value = 27) not]]] whileTrue: [i := i + 1].
              "BEL : un caractère ; ESC \\ : deux"
              i <= n ifTrue: [i := (self at: i) value = 7 ifTrue: [i + 1] ifFalse: [i + 2]]]
            ifFalse: [s nextPut: c. i := i + 1]]].
    ^s contents
  ]
]

Desktop extend [
  "le terminal a pu être modifié par un tiers (programme interactif) : tout réémettre"
  repaint [ screen invalidate. self invalidate ]
]

"Évaluation protégée pour les outils : #(réussi valeur-ou-message sortie). Une UserInterrupt
 (Ctrl-C dans l'outil : ToolJob>>interrupt) l'interrompt : #(false 'Interrupted' sortie)."
Object subclass: ToolEval [
  ToolEval class >> evaluate: aString for: anObject [ ^self evaluate: aString for: anObject tee: false ]
  "tee : la sortie captée est aussi recopiée sur le Transcript englobant (fenêtre Transcript du bureau)"
  "la sortie va directement dans aStream pendant l'évaluation (au fil de l'eau) ; rend #(ok valeur '')"
  ToolEval class >> evaluate: aString for: anObject live: aStream [
    | ok r |
    ok := true.
    Transcript redirectTo: aStream during: [
      r := [[Compiler evaluate: aString for: anObject]
              on: Error do: [:e | self debug: e. ok := false. e messageText]]
             on: UserInterrupt do: [:e | ok := false. e messageText]].
    ^Array with: ok with: r with: ''
  ]
  ToolEval class >> evaluate: aString for: anObject tee: aBoolean [
    | ok r out |
    ok := true.
    out := Transcript capture: [
      r := [[Compiler evaluate: aString for: anObject]
              on: Error do: [:e | self debug: e. ok := false. e messageText]]
             on: UserInterrupt do: [:e | ok := false. e messageText]].
    (aBoolean and: [Transcript isRedirected and: [out notEmpty]]) ifTrue: [Transcript show: out].
    ^Array with: ok with: r with: out withoutAnsi
  ]
  "erreur non traitée : débogueur si le bureau tourne (ne revient que pour abandonner : reprendre
   ou redémarrer un cadre continuent le calcul)"
  ToolEval class >> debug: anException [ ^(Smalltalk at: #Debugger) handle: anException ]
  "printString qui ne lève jamais d'erreur, tronqué à n caractères"
  ToolEval class >> print: anObject max: n [
    | s |
    s := [anObject printString] on: Error do: [:e | '<erreur d''affichage : ', e messageText, '>'].
    s := s withoutAnsi.
    ^s size > n ifTrue: [(s copyFrom: 1 to: n), '…'] ifFalse: [s]
  ]
  ToolEval class >> print: anObject [ ^self print: anObject max: 100000 ]
]

"Calcul lancé par un outil du bureau, dans un processus à part (priorité 4) : l'interface attend
 au plus `ToolJob grace` ms (un calcul court rend son résultat tout de suite, comme avant) puis
 reprend la main ; le résultat arrive alors par la file du bureau. `then:` est toujours exécuté
 dans l'interface. Ctrl-C dans l'outil : interrupt (UserInterrupt dans le calcul)."
Object subclass: ToolJob [
  | desktop process result finished detached onDone |
  Grace := 1000.
  ToolJob class >> grace [ ^Grace ]
  ToolJob class >> grace: ms [ Grace := ms ]
  ToolJob class >> run: aBlock in: aDesktop then: doneBlock [ ^self new start: aBlock in: aDesktop then: doneBlock ]
  "idem en conservant d'un calcul à l'autre les variables d'environnement du processus nommées par
   les clés de state (ex. #envOverlay : variables d'environnement propres à un outil) : le calcul
   les reçoit au départ, et les rend à la fin"
  ToolJob class >> run: aBlock in: aDesktop keeping: state then: doneBlock [
    ^self run: [| env r |
        env := Processor activeProcess environment.
        state keysAndValuesDo: [:k :v | env at: k put: v].
        r := aBlock value.
        state keys do: [:k | state at: k put: (env at: k ifAbsent: [nil])].
        r]
      in: aDesktop then: doneBlock
  ]
  "état initial à conserver pour un nouvel outil : variables d'environnement de l'appelant"
  ToolJob class >> newState [ ^Dictionary new at: #envOverlay put: Fs envOverlay; yourself ]
  start: aBlock in: aDesktop then: doneBlock [
    | done |
    desktop := aDesktop. onDone := doneBlock. finished := false. detached := false.
    done := Semaphore new.
    process := [result := aBlock value. self finishedSignaling: done] newProcess.
    process priority: Processor userSchedulingPriority.
    process name: 'calcul'.
    process resume.
    done waitTimeoutMs: Grace.
    Smalltalk withoutInterrupts: [finished ifFalse: [detached := true]].
    detached ifFalse: [self complete].
    ^self
  ]
  finishedSignaling: done [
    Smalltalk withoutInterrupts: [
      finished := true.
      detached ifTrue: [desktop defer: [self complete]] ifFalse: [done signal]]
  ]
  complete [ process := nil. onDone value: result ]
  isRunning [ ^process notNil ]
  process [ ^process ]
  interrupt [ process isNil ifFalse: [process signal: UserInterrupt new] ]
  "abandon (fenêtre fermée) : le calcul est terminé, son résultat ignoré"
  abort [ | p | p := process. process := nil. p isNil ifFalse: [p terminate] ]
]

"--- Workspace : éditeur de code + sortie. Ctrl-D do it, Ctrl-P print it, Ctrl-O / Alt-I inspect it ;
 l'évaluation tourne dans un processus à part (ToolJob) : Ctrl-C l'interrompt."
Object subclass: Workspace [
  | desktop window editor output job keep |
  Workspace class >> openIn: aDesktop [ ^self openIn: aDesktop text: '' ]
  Workspace class >> openIn: aDesktop text: aString [ ^aDesktop sync: [self new openIn: aDesktop text: aString] ]
  openIn: aDesktop text: aString [
    | split |
    desktop := aDesktop.
    keep := ToolJob newState.
    editor := TextView new.
    editor highlight: true.
    editor text: aString.
    output := TextView new.
    output readOnly: true.
    split := SplitView vertical: (Array with: editor with: output).
    split weights: #(3 1).
    window := desktop open: split title: 'Workspace'.
    window onKey: [:ev | self handleKey: ev].
    window onClose: [:w | job isNil ifFalse: [job abort]].
    window menuBlock: [Array
      with: 'Do it (Ctrl-D)' -> [self doIt]
      with: 'Print it (Ctrl-P)' -> [self printIt]
      with: 'Inspect it (Ctrl-O)' -> [self inspectIt]
      with: 'Effacer la sortie' -> [output text: '']].
    window focusView: editor.
    ^self
  ]
  window [ ^window ]
  editor [ ^editor ]
  output [ ^output ]
  isRunning [ ^job notNil and: [job isRunning] ]
  handleKey: ev [
    | c |
    c := Key code: ev.
    (Key ctrl: ev) ifTrue: [
      "Ctrl-C pendant un calcul : l'interrompre (sinon, copier)"
      (c = 99 and: [self isRunning]) ifTrue: [job interrupt. ^true].
      c = 100 ifTrue: [self doIt. ^true].
      c = 112 ifTrue: [self printIt. ^true].
      c = 111 ifTrue: [self inspectIt. ^true]].
    ((Key alt: ev) and: [c = 105]) ifTrue: [self inspectIt. ^true].
    ^false
  ]
  "évalue la sélection (ou la ligne) dans un processus à part ; la sortie va dans le panneau du bas ;
   aBlock reçoit #(ok valeur sortie) dans l'interface"
  evaluate: aBlock [
    | src |
    self isRunning ifTrue: [^desktop message: 'Évaluation en cours (Ctrl-C pour l''interrompre)'].
    src := editor selectionOrLine.
    window title: 'Workspace *'.
    job := ToolJob run: [ToolEval evaluate: src for: nil tee: true] in: desktop keeping: keep then: [:r |
      job := nil.
      window title: 'Workspace'.
      self show: r.
      aBlock value: r]
  ]
  show: r [
    (r at: 3) isEmpty ifFalse: [output appendLine: ((r at: 3) last value = 10 ifTrue: [(r at: 3) copyFrom: 1 to: (r at: 3) size - 1] ifFalse: [r at: 3])].
    (r at: 1) ifFalse: [
      output appendLine: 'Erreur : ', (r at: 2).
      desktop message: 'Erreur : ', (r at: 2)].
    output keepLast: 500
  ]
  doIt [ self evaluate: [:r | ] ]
  printIt [ self evaluate: [:r | self printResult: r] ]
  printResult: r [
    | s |
    (r at: 1) ifFalse: [^self].
    editor hasSelection
      ifTrue: [| range | range := editor selectionRange. editor clearSelection. editor row: (range at: 3) col: (range at: 4)]
      ifFalse: [editor row: editor row col: editor currentLine size].
    s := ' ', (ToolEval print: (r at: 2) max: 2000).
    editor startSelection.
    editor insert: s.
    editor startSelection
  ]
  inspectIt [ self evaluate: [:r | (r at: 1) ifTrue: [Inspector inspect: (r at: 2) in: desktop]] ]
]

"--- Transcript : affiche la sortie captée par le bureau"
TextView subclass: TranscriptView [
  | desktop shown |
  desktop: aDesktop [ desktop := aDesktop. shown := -1. self readOnly: true ]
  sync [
    | t |
    t := desktop transcript.
    t size = shown ifFalse: [
      shown := t size.
      self text: t contents.
      self keepLast: 1000.
      self moveToEnd]
  ]
  drawOn: c [ self sync. super drawOn: c ]
]

Object subclass: TranscriptTool [
  TranscriptTool class >> openIn: aDesktop [
    | v w |
    aDesktop isUIProcess ifFalse: [^aDesktop sync: [self openIn: aDesktop]].
    w := aDesktop windowTitled: 'Transcript'.
    w isNil ifFalse: [aDesktop activate: w. ^w].
    v := TranscriptView new.
    v desktop: aDesktop.
    w := aDesktop open: v title: 'Transcript'.
    w menuBlock: [Array with: 'Effacer' -> [aDesktop transcript reset. v sync]].
    ^w
  ]
]

"--- Inspector : champs à gauche, valeur à droite, évaluation (self = l'objet) en bas.
 Entrée / clic sur le champ sélectionné = l'inspecter ; ← ou Backspace dans la liste = revenir."
Object subclass: Inspector [
  | desktop window object stack fields valueView input job |
  Inspector class >> inspect: anObject in: aDesktop [ ^aDesktop sync: [self new setDesktop: aDesktop; open: anObject] ]
  setDesktop: aDesktop [ desktop := aDesktop. stack := OrderedCollection new ]
  object [ ^object ]
  window [ ^window ]
  fields [ ^fields ]
  valueView [ ^valueView ]
  input [ ^input ]
  stack [ ^stack ]
  open: anObject [
    | top split |
    fields := ListView new.
    fields displayBlock: [:a | a key].
    fields onSelect: [:a | self showField: a].
    fields onOpen: [:a | self dive: a value].
    valueView := TextView new.
    valueView readOnly: true.
    input := LineInput new.
    input onAccept: [:src | self evaluate: src].
    top := SplitView horizontal: (Array with: fields with: valueView).
    top weights: #(1 2).
    split := SplitView vertical: (Array with: top with: input).
    split weights: #(1 -1).
    window := desktop open: split title: 'Inspecteur'.
    window onKey: [:ev | self handleKey: ev].
    window menuBlock: [Array
      with: 'Inspecter le champ' -> [fields open]
      with: 'Revenir' -> [self back]
      with: 'Navigateur sur la classe' -> [(Browser openIn: desktop) selectClass: object class]].
    self show: anObject.
    window focusView: fields.
    ^self
  ]
  "champs : self, variables d'instance nommées, éléments indexés (500 au plus)"
  fieldsOf: o [
    | r names n |
    r := OrderedCollection new.
    r add: 'self' -> o.
    names := o class allInstVarNames.
    1 to: o instSize do: [:i |
      r add: (i <= names size ifTrue: [names at: i] ifFalse: ['slot ', i printString]) -> (o instVarAt: i)].
    (o isString or: [o isKindOf: Integer]) ifFalse: [
      n := o basicSize min: 500.
      1 to: n do: [:i | r add: i printString -> (o basicAt: i)]].
    ^r
  ]
  show: anObject [
    object := anObject.
    fields items: (self fieldsOf: object).
    fields selection: 1.
    self showField: fields selectedItem.
    window title: 'Inspecteur : ', (ToolEval print: object class max: 40).
    desktop invalidate
  ]
  showField: a [ a isNil ifFalse: [valueView text: (ToolEval print: a value)] ]
  dive: anObject [ stack add: object. self show: anObject ]
  back [ stack isEmpty ifFalse: [self show: stack removeLast] ]
  refresh [
    | i |
    i := fields selection.
    fields items: (self fieldsOf: object).
    fields selection: i.
    self showField: fields selectedItem
  ]
  evaluate: src [
    (job notNil and: [job isRunning]) ifTrue: [^desktop message: 'Évaluation en cours'].
    job := ToolJob run: [ToolEval evaluate: src for: object] in: desktop then: [:r |
      job := nil.
      valueView text: ((r at: 3), ((r at: 1)
        ifTrue: [ToolEval print: (r at: 2)]
        ifFalse: ['Erreur : ', (r at: 2)])).
      (r at: 1) ifTrue: [| i | i := fields selection. fields items: (self fieldsOf: object). fields selection: i]]
  ]
  handleKey: ev [
    | c |
    c := Key code: ev.
    (window focusView == fields and: [c = Key left or: [c = Key backspace]]) ifTrue: [self back. ^true].
    ^false
  ]
]

"--- liste de méthodes (senders, implementors) avec leur source éditable"
Object subclass: MethodList [
  | desktop window list source notes |
  MethodList class >> openIn: aDesktop title: aString methods: aCollection [
    ^self openIn: aDesktop title: aString methods: aCollection notes: nil
  ]
  "notes : Dictionary miroir de méthode -> textes, affichés après la méthode (problèmes d'un modèle)"
  MethodList class >> openIn: aDesktop title: aString methods: aCollection notes: aDictionary [
    ^aDesktop sync: [(self new setNotes: aDictionary) openIn: aDesktop title: aString methods: aCollection]
  ]
  setNotes: aDictionary [ notes := aDictionary ]
  noteFor: m [
    | n s |
    notes isNil ifTrue: [^''].
    n := notes at: m ifAbsent: [nil].
    (n isNil or: [n isEmpty]) ifTrue: [^''].
    s := WriteStream on: (String new: 32).
    n do: [:t | s nextPutAll: ' — '; nextPutAll: t].
    ^s contents
  ]
  window [ ^window ]
  list [ ^list ]
  source [ ^source ]
  openIn: aDesktop title: aString methods: aCollection [
    | split |
    desktop := aDesktop.
    list := ListView new.
    list displayBlock: [:m | m printString , (self noteFor: m)].
    list onSelect: [:m | source text: (m isNil ifTrue: [''] ifFalse: [m sourceString])].
    source := TextView new.
    source highlight: true.
    split := SplitView vertical: (Array with: list with: source).
    split weights: #(1 2).
    window := desktop open: split title: aString.
    window onKey: [:ev | ((Key ctrl: ev) and: [(Key code: ev) = 115]) ifTrue: [self accept. true] ifFalse: [false]].
    "miroirs de méthodes (une CompiledMethod donne son miroir dans le système vivant)"
    list items: ((aCollection asArray collect: [:m | m asMethodMirror]) sort: [:a :b | a printString <= b printString]; yourself).
    list selection: 1.
    window focusView: list.
    ^self
  ]
  accept [
    | m err new |
    m := list selectedItem.
    m isNil ifTrue: [^nil].
    err := nil.
    new := m methodClass compile: source text ifFail: [:e | err := e. nil].
    err isNil ifFalse: [desktop message: 'Erreur : ', err messageText. ^nil].
    desktop message: 'Compilé : ', new printString.
    ^new
  ]
]

"--- Shell : sortie défilante + ligne de commande ; chaque shell garde son répertoire courant"
"sortie en lecture seule qui ne prend pas le focus (un clic laisse la saisie active)"
"sortie du ShellTool : texte en lecture seule, non focalisable ; des lignes peuvent être liées à un
 objet (ShellLine : FileEntry, GrepMatch, Job…), leur partie cliquable mise en évidence ; un clic
 (au relâchement) sur une ligne liée appelle onLink: [:objet :x :y | ] (coordonnées de l'écran) ;
 selectedLink = ligne liée choisie au clavier (dessinée en inverse)"
TextView subclass: OutputView [
  | links removed onLink selectedLink |
  canFocus [ ^false ]
  onLink: aBlock [ onLink := aBlock ]
  links [ ^links ifNil: [links := Dictionary new] ]
  removed [ ^removed ifNil: [0] ]
  "ajoute une ligne (ShellLine) ; liée, elle retient son objet"
  appendShellLine: aShellLine [
    self appendLine: aShellLine text.
    aShellLine isLink ifTrue: [self links at: self removed + self lineCount put: aShellLine]
  ]
  "lien de la ligne r (à partir de 0), nil si elle n'est pas liée"
  linkAtRow: r [ ^self links at: self removed + r + 1 ifAbsent: [nil] ]
  "lignes liées (indices à partir de 0), dans l'ordre"
  linkedRows [ ^(self links keys collect: [:k | k - self removed - 1]) asArray sort; yourself ]
  selectedLink [ ^selectedLink ]
  selectedLink: r [ selectedLink := r. r isNil ifFalse: [self scrollToRow: r] ]
  scrollToRow: r [
    r < top ifTrue: [top := r].
    r >= (top + self visibleRows) ifTrue: [top := r - self visibleRows + 1]
  ]
  keepLast: n [
    | before gone |
    before := self lineCount.
    super keepLast: n.
    gone := before - self lineCount.
    gone > 0 ifTrue: [
      removed := self removed + gone.
      (self links keys select: [:k | k <= removed]) do: [:k | links removeKey: k].
      (selectedLink notNil and: [selectedLink < gone]) ifTrue: [selectedLink := nil].
      selectedLink isNil ifFalse: [selectedLink := selectedLink - gone]]
  ]
  text: aString [ super text: aString. links := nil. removed := 0. selectedLink := nil ]
  drawOn: c [
    | t |
    super drawOn: c.
    t := self theme.
    0 to: (self visibleRows min: self lineCount - top) - 1 do: [:y | | l line x a |
      l := self linkAtRow: top + y.
      (l notNil and: [l from > 0]) ifTrue: [
        line := self lineAt: top + y.
        x := (Utf8 columnsOf: (line copyFrom: 1 to: l from - 1)) - left.
        a := l object shellLinkAttr ifNil: [t normal + Attr underline].
        top + y = selectedLink ifTrue: [a := t selectedFocus].
        x >= 0 ifTrue: [c text: (line copyFrom: l from to: (l to min: line size)) x: x y: y attr: a]]]
  ]
  handleMouse: m [
    | l |
    (m isLeft and: [m isPress or: [m isRelease]]) ifTrue: [
      l := self linkAtRow: top + m y.
      l notNil ifTrue: [
        (m isRelease and: [onLink notNil]) ifTrue: [onLink value: l object value: self absoluteX + m x value: self absoluteY + m y].
        ^true]].
    ^super handleMouse: m
  ]
]

"sortie d'une commande du ShellTool, écrite par le processus de calcul : ajoutée au panneau au
 fur et à mesure (par la file du bureau)"
Object subclass: ShellOutput [
  | tool started |
  ShellOutput class >> on: aShellTool [ ^self basicNew setTool: aShellTool ]
  setTool: aShellTool [ tool := aShellTool. started := false ]
  nextPutAll: aString [
    | first |
    aString isEmpty ifTrue: [^aString].
    first := started not.
    started := true.
    tool desktop defer: [tool appendLive: aString first: first].
    ^aString
  ]
  nextPut: c [ ^self nextPutAll: (String with: c) ]
]

Object subclass: ShellTool [
  | desktop window output input cwd number job keep |
  Count := 0.
  ShellTool class >> openIn: aDesktop [ ^aDesktop sync: [self new openIn: aDesktop] ]
  desktop [ ^desktop ]
  window [ ^window ]
  output [ ^output ]
  input [ ^input ]
  cwd [ ^cwd ]
  desktop [ ^desktop ]
  openIn: aDesktop [
    | split |
    desktop := aDesktop.
    Count := Count + 1.
    number := Count.
    cwd := Fs cwdOrNil.
    "variables d'environnement propres à ce shell (export dans un shell : pas dans les autres)"
    keep := ToolJob newState.
    output := OutputView new.
    output readOnly: true.
    output onLink: [:o :x :y | self openActionsFor: o atX: x y: y].
    input := LineInput new.
    input onAccept: [:line | self run: line].
    split := SplitView vertical: (Array with: output with: input).
    split weights: #(1 -1).
    window := desktop open: split title: self titleString.
    window menuBlock: [Array with: 'Effacer' -> [output text: '']].
    window onKey: [:ev | self handleKey: ev].
    window onClose: [:w | job isNil ifFalse: [job abort]].
    window focusView: input.
    ^self
  ]
  isRunning [ ^job notNil and: [job isRunning] ]
  "Ctrl-C pendant une commande : l'interrompre ; Ctrl-↑ : choisir une entrée liée des résultats
   (↑↓, Entrée = ouvrir, Maj-F10 ou m = menu, Échap = revenir à la saisie)"
  handleKey: ev [
    | c |
    c := Key code: ev.
    ((Key ctrl: ev) and: [c = 99 and: [self isRunning]]) ifTrue: [job interrupt. ^true].
    output selectedLink notNil ifTrue: [^self linkKey: ev].
    ((Key ctrl: ev) and: [c = Key up]) ifTrue: [self selectLink: -1. ^true].
    ^false
  ]
  linkKey: ev [
    | c rows i l |
    c := Key code: ev.
    rows := output linkedRows.
    i := rows indexOf: output selectedLink.
    (c = Key up) ifTrue: [i > 1 ifTrue: [output selectedLink: (rows at: i - 1)]. ^true].
    (c = Key down) ifTrue: [i < rows size ifTrue: [output selectedLink: (rows at: i + 1)]. ^true].
    c = Key escape ifTrue: [output selectedLink: nil. ^true].
    l := output linkAtRow: output selectedLink.
    l isNil ifTrue: [output selectedLink: nil. ^false].
    c = Key enter ifTrue: [output selectedLink: nil. l object shellDefaultActionIn: self. ^true].
    (c = 109 or: [c = (Key function: 10) and: [Key shift: ev]]) ifTrue: [
      self openActionsFor: l object atX: output absoluteX + 2 y: output absoluteY + output selectedLink - output top + 1.
      ^true].
    "autre touche : retour à la saisie"
    output selectedLink: nil.
    ^false
  ]
  "Ctrl-↑ : la dernière entrée liée"
  selectLink: n [
    | rows |
    rows := output linkedRows.
    rows isEmpty ifTrue: [^desktop message: 'Aucune entrée dans les résultats'].
    output selectedLink: rows last
  ]

  "--- actions sur les entrées des résultats (96-shellactions.st)"
  "menu de l'objet ; placé pour que sa première entrée (Ouvrir) soit sous le pointeur : un
   double-clic l'ouvre"
  openActionsFor: anObject atX: x y: y [
    | entries |
    entries := anObject shellActionsIn: self.
    (entries isNil or: [entries isEmpty]) ifTrue: [^self].
    desktop openMenu: entries atX: x - 1 y: y - 1
  ]
  "commande exécutée comme si elle avait été tapée (prompt, historique)"
  runCommand: aString [
    | h |
    h := input history.
    (h isEmpty or: [h last ~= aString]) ifTrue: [h add: aString].
    self run: aString
  ]
  insertText: aString [ input insert: aString. window focusView: input ]
  copyText: aString [ TextView clipboard: aString. desktop message: 'Copié : ' , aString ]
  prompt: label initial: text then: aBlock [ desktop prompt: label initial: text then: aBlock ]
  confirm: label then: aBlock [ desktop confirm: label then: aBlock ]
  inspect: anObject [ Inspector inspect: anObject in: desktop ]
  "nouveau shell dans ce répertoire"
  openShellAt: aPath [
    | t |
    t := ShellTool openIn: desktop.
    t setCwd: aPath.
    ^t
  ]
  setCwd: aPath [ cwd := aPath. window title: self titleString ]
  "remet une commande dans la ligne de saisie"
  editCommand: aString [ input text: aString. input moveToEnd. window focusView: input ]
  "texte dans un éditeur (document sans fichier, non modifié)"
  openText: aString title: aTitle [
    | e |
    e := TextEditor openIn: desktop.
    desktop sync: [e setText: aString name: aTitle].
    ^e
  ]
  titleString [ ^'Shell ', number printString, (cwd isNil ifTrue: [''] ifFalse: [' ', cwd]) ]
  prompt [ ^cwd isNil ifTrue: ['st> '] ifFalse: ['st:', cwd, '> '] ]
  "la commande tourne dans un processus à part, dans le répertoire du shell (cwd du processus)"
  run: line [
    | dir record |
    self isRunning ifTrue: [^desktop message: 'Commande en cours (Ctrl-C pour l''interrompre)'].
    line isEmpty ifTrue: [^output appendLine: self prompt].
    record := ShellCommandRecord tool: self line: line cwd: cwd at: 0.
    output appendShellLine: (ShellLine text: self prompt, line object: record from: 0 to: 0).
    record startedAt: output removed + output lineCount.
    line = ':clear' ifTrue: [output text: ''. ^self].
    dir := cwd.
    job := ToolJob run: [| r |
        dir isNil ifFalse: [[Fs chdir: dir] on: Error do: [:e | ]].
        "sortie au fil de l'eau : Transcript et programmes lancés par run (Fs echoing)"
        Processor activeProcess environment at: #liveOutput put: true.
        Processor activeProcess environment at: #desktop put: desktop.
        r := ToolEval evaluate: line for: nil live: (ShellOutput on: self).
        "le texte du résultat dépend du processus (ex. pwd) : calculé ici, pas dans l'interface"
        Array with: r with: Fs cwdOrNil with: (self resultLines: r)]
      in: desktop
      keeping: keep
      then: [:a | job := nil. self show: (a at: 1) text: (a at: 3) cwd: (a at: 2).
        record finishedAt: output removed + output lineCount]
  ]
  resultText: r [
    | ls |
    ls := self resultLines: r.
    ls isNil ifTrue: [^nil].
    ^(ls inject: '' into: [:acc :l | acc isEmpty ifTrue: [l text] ifFalse: [acc , (String with: (Character value: 10)) , l text]])
  ]
  "lignes du résultat (ShellLine, liées aux objets montrés), nil s'il n'y a rien à afficher"
  resultLines: r [
    | ls |
    (r at: 1) ifFalse: [^Array with: (ShellLine text: 'Erreur : ', (r at: 2))].
    (r at: 2) isSilentResult ifTrue: [^nil].
    ls := [(r at: 2) shellLines] on: Error do: [:e | (ToolEval print: (r at: 2)) linesWithFinal asArray collect: [:x | ShellLine text: x]].
    ls isEmpty ifTrue: [ls := Array with: (ShellLine text: '')].
    ^(Array with: ((ls at: 1) prefixedBy: '=> ')) , (ls copyFrom: 2 to: ls size)
  ]
  "texte reçu pendant la commande (dans l'interface) : sur une nouvelle ligne après le prompt"
  appendLive: aString first: isFirst [
    isFirst ifTrue: [output appendLine: aString] ifFalse: [output appendText: aString].
    output keepLast: 2000
  ]
  "lignes du résultat, sans ligne vide si la sortie au fil de l'eau finissait par un saut de ligne"
  appendResult: lines [
    (lines isKindOf: String) ifTrue: [^self appendResult: (Array with: (ShellLine text: lines))].
    lines doWithIndex: [:l :i |
      (i = 1 and: [output lines last isEmpty])
        ifTrue: [output appendText: l text.
          l isLink ifTrue: [output links at: output removed + output lineCount put: l]]
        ifFalse: [output appendShellLine: l]]
  ]
  show: r text: aString cwd: newCwd [
    | out |
    out := r at: 3.
    out isEmpty ifFalse: [output appendLine: ((out notEmpty and: [out last value = 10]) ifTrue: [out copyFrom: 1 to: out size - 1] ifFalse: [out])].
    aString isNil ifFalse: [self appendResult: aString].
    output keepLast: 2000.
    cwd := newCwd.
    window title: self titleString.
    "un programme interactif (run tty:) a pu écrire sur le terminal"
    desktop repaint
  ]
]

Eval [
  Desktop registerTool: 'Workspace' action: [:d | Workspace openIn: d].
  Desktop registerTool: 'Navigateur de classes' action: [:d | Browser openIn: d].
  Desktop registerTool: 'Transcript' action: [:d | TranscriptTool openIn: d].
  Desktop registerTool: 'Shell' action: [:d | ShellTool openIn: d]
]
