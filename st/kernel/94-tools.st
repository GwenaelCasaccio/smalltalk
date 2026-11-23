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
  "la sortie va directement dans aStream pendant l'évaluation (au fil de l'eau) ; rend #(ok valeur ''
   pile). Shells : une erreur n'ouvre pas le débogueur (une commande qui échoue, cd vers un chemin
   absent… : message dans le bloc) ; le texte de la pile est relevé tout de suite (ses contextes
   seraient recyclés ensuite). Variable #debugErrors du processus : débogueur comme ailleurs"
  ToolEval class >> evaluate: aString for: anObject live: aStream [
    | ok r frames debug |
    ok := true. frames := nil.
    debug := Processor activeProcess environment at: #debugErrors ifAbsent: [false].
    Transcript redirectTo: aStream during: [
      r := [[Compiler evaluate: aString for: anObject]
              on: Error do: [:e |
                ok := false.
                debug == true
                  ifTrue: [self debug: e. e messageText]
                  ifFalse: [frames := self framesTextOf: e. self describe: e]]]
             on: UserInterrupt do: [:e | ok := false. e messageText]].
    ^Array with: ok with: r with: '' with: frames
  ]
  "message d'une erreur pour l'utilisateur (le nom de sa classe s'il n'en a pas)"
  ToolEval class >> describe: anError [
    | m |
    m := [anError messageText] on: Error do: [:x | nil].
    ^(m isNil or: [m isEmpty]) ifTrue: [anError class name asString] ifFalse: [m]
  ]
  "pile de l'erreur en texte (une ligne par cadre : Classe>>sélecteur ligne N), nil si indisponible"
  ToolEval class >> framesTextOf: anError [
    ^[ | w |
      w := WriteStream on: String new.
      ((anError respondsTo: #debugFrames) ifTrue: [anError debugFrames] ifFalse: [#()]) do: [:f |
        w nextPutAll: f label; nextPutAll: ' ligne '; print: f currentLine; nl].
      w contents] on: Error do: [:x | nil]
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
  ToolJob class >> run: aBlock in: aDesktop then: doneBlock [ ^self new start: aBlock in: aDesktop grace: Grace then: doneBlock ]
  "grace: 0 = l'interface n'attend pas (le résultat arrive toujours par la file du bureau)"
  ToolJob class >> run: aBlock in: aDesktop grace: ms then: doneBlock [ ^self new start: aBlock in: aDesktop grace: ms then: doneBlock ]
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
  start: aBlock in: aDesktop grace: ms then: doneBlock [
    | done |
    desktop := aDesktop. onDone := doneBlock. finished := false. detached := false.
    done := Semaphore new.
    process := [result := aBlock value. self finishedSignaling: done] newProcess.
    process priority: Processor userSchedulingPriority.
    process name: 'calcul'.
    process resume.
    ms > 0 ifTrue: [done waitTimeoutMs: ms].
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

"--- volet des variables du Workspace : titre + liste des variables de la session affectées dans le
 Workspace (libellé : Workspace>>variableLabel:) ; Entrée ou clic = inspecter la valeur"
View subclass: WorkspaceVariablesPane [
  | list |
  initView [ super initView. list := NavList new. list parent: self ]
  list [ ^list ]
  children [ ^Array with: list ]
  layout [ list bounds: (Rect x: 0 y: 1 width: bounds width height: (bounds height - 1 max: 0)) ]
  drawOn: c [
    | a |
    a := list hasFocus ifTrue: [self theme titleFocus] ifFalse: [self theme title].
    c fill: (Rect x: 0 y: 0 width: c width height: 1) attr: a.
    c text: 'Variables (' , list items size printString , ')' x: 0 y: 0 width: c width attr: a.
    self drawChildrenOn: c
  ]
]

"--- cadre à une vue remplaçable (corps du Workspace : avec ou sans le volet des variables)"
View subclass: WorkspaceFrame [
  | body |
  body [ ^body ]
  body: aView [ body := aView. aView parent: self. bounds isNil ifFalse: [self layout] ]
  children [ ^Array with: body ]
  layout [ body isNil ifFalse: [body bounds: (Rect x: 0 y: 0 width: bounds width height: bounds height)] ]
  drawOn: c [ self drawChildrenOn: c ]
]

"--- Workspace : éditeur de code + sortie. Ctrl-D do it, Ctrl-P print it, Ctrl-O / Alt-I inspect it ;
 l'évaluation tourne dans un processus à part (ToolJob) : Ctrl-C l'interrompt."
Application subclass: Workspace [
  | window editor output job keep vars frame main side varPane session history evalKind draftVersion |
  Workspace class >> appDescription [ ^'évaluer du code Smalltalk (do it, print it, inspect it, profile it)' ]
  Workspace class >> appCategory [ ^'Développement' ]
  Workspace class >> defineActions: a [
    super defineActions: a.
    (a name: #doIt label: 'Do it' do: [:w | w doIt]) category: 'Exécution'.
    (a name: #printIt label: 'Print it' do: [:w | w printIt]) category: 'Exécution'.
    (a name: #inspectIt label: 'Inspect it' do: [:w | w inspectIt]) category: 'Exécution'.
    (a name: #profileIt label: 'Profile it' do: [:w | w profileIt]) category: 'Exécution'.
    (a name: #debugIt label: 'Déboguer' do: [:w | w debugIt]) category: 'Exécution'.
    ((a name: #interrupt label: 'Interrompre' do: [:w | w interrupt]) category: 'Exécution'; yourself) enabled: [:w | w isRunning].
    (a name: #browseClass label: 'Navigateur de la classe' do: [:w | w editor codeNavigation: 98]) category: 'Code'; shortcutText: 'Ctrl-B'.
    (a name: #implementors label: 'Implementors' do: [:w | w editor codeNavigation: 109]) category: 'Code'; shortcutText: 'Ctrl-M'.
    (a name: #senders label: 'Senders' do: [:w | w editor codeNavigation: 110]) category: 'Code'; shortcutText: 'Ctrl-N'.
    (a name: #showVariables label: 'Variables (types)' do: [:w | w showVariables]) category: 'Affichage'.
    ((a name: #variablesPane label: 'Volet des variables' do: [:w | w toggleVariablesPane])
      category: 'Affichage'; yourself) checked: [:w | w showsVariablesPane].
    ((a name: #keepHistory label: 'Garder l''historique' do: [:w | w toggleHistory])
      category: 'Affichage'; yourself) checked: [:w | EvalHistory enabled].
    (a name: #clearOutput label: 'Effacer la sortie' do: [:w | w output text: '']) category: 'Affichage'
  ]
  Workspace class >> defineKeys: k [
    super defineKeys: k.
    #(#('Ctrl-D' #doIt) #('Ctrl-P' #printIt) #('Ctrl-O' #inspectIt) #('Alt-I' #inspectIt) #('Alt-P' #profileIt) #('Alt-D' #debugIt)
      #('Ctrl-C' #interrupt) #('Alt-V' #variablesPane)) do: [:p | k bind: (p at: 1) to: (p at: 2)]
  ]
  start [ self openIn: desktop text: '' ]
  "--- historique des évaluations (89-evalhistory.st) : une session par fenêtre, créée à la première
   évaluation (ou au premier brouillon non vide) ; nil si l'historique est coupé ou inutilisable"
  history [ ^history ifNil: [EvalHistory default] ]
  "un autre historique pour cette fenêtre (tests)"
  history: anEvalHistory [ history := anEvalHistory ]
  session [ ^session ]
  "reprend la session n° (rouverte depuis l'historique) : ses évaluations suivantes y vont"
  session: anId [ session := anId. draftVersion := editor version ]
  ensureSession [
    | h |
    session isNil ifFalse: [^session].
    (h := self history) isNil ifTrue: [^nil].
    ^session := h newSession
  ]
  "r = #(ok valeur-ou-message sortie) de ToolEval"
  recordEvaluation: aString result: r micros: n [
    | h e v |
    (h := self history) isNil ifTrue: [^self].
    self ensureSession isNil ifTrue: [^self].
    e := EvalEntry text: aString.
    e session: session; kind: (evalKind ifNil: [#doIt]); micros: n; output: (r at: 3).
    (r at: 1)
      ifTrue: [
        v := r at: 2.
        e result: (ToolEval print: v max: EvalHistory maxResult).
        e resultClass: (ToolEval print: v class max: 200)]
      ifFalse: [
        e status: ((r at: 2) = 'Interrupted' ifTrue: [#interrupted] ifFalse: [#error]).
        e result: (r at: 2)].
    h record: e.
    self saveDraft
  ]
  "texte de l'éditeur gardé comme brouillon de la session (s'il a changé ; une session est créée
   pour un texte non vide)"
  saveDraft [
    | h t |
    editor isNil ifTrue: [^self].
    draftVersion = editor version ifTrue: [^self].
    (h := self history) isNil ifTrue: [^self].
    t := editor text.
    (session isNil and: [t trimSeparators isEmpty]) ifTrue: [^self].
    self ensureSession isNil ifTrue: [^self].
    h draft: t of: session.
    draftVersion := editor version
  ]
  toggleHistory [
    EvalHistory enabled: EvalHistory enabled not.
    desktop message: (EvalHistory enabled
      ifTrue: ['Historique des évaluations gardé']
      ifFalse: ['Historique des évaluations coupé (rien n''est plus gardé)'])
  ]
  interrupt [ self isRunning ifTrue: [job interrupt] ]
  "carte des types du texte (bulles : 94-typestools.st) ; nil ici"
  typeMapFor: aString [ ^nil ]
  "vérification des types avant l'évaluation, liste des variables (94-typestools.st) ; rien ici"
  checkBeforeEvaluating: aString from: row [ ]
  showVariables [ ]
  "variables de la session affectées dans ce Workspace (noms)"
  variables [ ^vars ifNil: [vars := OrderedCollection new] ]
  "retient les variables affectées sans déclaration par le texte évalué (globales de la session)"
  noteVariablesOf: aString [
    | tree temps |
    tree := [StParser new parseDoIt: aString] on: Error do: [:e | nil].
    tree isNil ifTrue: [^self].
    temps := tree body temporaries collect: [:v | v name asString].
    tree allNodes do: [:n | | name |
      (n isAssignment and: [(name := n variable name asString) first isLowercase and: [(temps includes: name) not]]) ifTrue: [
        (self variables includes: name) ifFalse: [self variables add: name]]]
  ]
  "valeur actuelle d'une variable de la session"
  valueOfVariable: aName [ ^Smalltalk at: aName asSymbol ifAbsent: [nil] ]
  "libellé d'une variable dans le volet (94-typestools.st y ajoute le type)"
  variableLabel: aName [ ^aName , ' = ' , (ToolEval print: (self valueOfVariable: aName) max: 60) ]
  varPane [ ^varPane ]
  showsVariablesPane [ ^frame notNil and: [frame body == side] ]
  "volet des variables relu (valeurs et libellés)"
  refreshVariables [
    varPane isNil ifTrue: [^self].
    varPane list displayBlock: [:n | self variableLabel: n].
    varPane list items: self variables asArray.
    varPane invalidate
  ]
  toggleVariablesPane [
    self showsVariablesPane
      ifTrue: [frame body: main. window focusView: editor]
      ifFalse: [self refreshVariables. frame body: side].
    desktop invalidate
  ]
  Workspace class >> openIn: aDesktop [ ^self openIn: aDesktop text: '' ]
  Workspace class >> openIn: aDesktop text: aString [ ^self runNew: [:app | app openIn: aDesktop text: aString] in: aDesktop ]
  openIn: aDesktop text: aString [
    | split |
    self attachTo: aDesktop.
    keep := ToolJob newState.
    editor := TextView new.
    editor highlight: true.
    editor typeSource: [:v | self typeMapFor: v text].
    editor text: aString.
    output := TextView new.
    output readOnly: true.
    split := SplitView vertical: (Array with: editor with: output).
    split weights: #(3 1).
    main := split.
    varPane := WorkspaceVariablesPane new.
    varPane list onOpen: [:n | Inspector inspect: (self valueOfVariable: n) in: desktop].
    self refreshVariables.
    side := SplitView horizontal: (Array with: main with: varPane).
    side weights: #(3 1).
    frame := WorkspaceFrame new.
    frame body: side.
    window := self open: frame title: 'Workspace'.
    window onClose: [:w | job isNil ifFalse: [job abort]. self saveDraft].
    draftVersion := editor version.
    window menuBlock: [self contextMenuEntries].
    window focusView: editor.
    ^self
  ]
  window [ ^window ]
  editor [ ^editor ]
  output [ ^output ]
  isRunning [ ^job notNil and: [job isRunning] ]
  "évalue la sélection (ou la ligne) dans un processus à part ; la sortie va dans le panneau du bas ;
   aBlock reçoit #(ok valeur sortie) dans l'interface"
  evaluate: aBlock [ ^self evaluate: aBlock transform: [:s | s] ]
  "aTransform : texte réellement évalué (Profile it : le texte dans un bloc profilé)"
  evaluate: aBlock transform: aTransform [
    | src text kind start |
    self isRunning ifTrue: [^desktop message: 'Évaluation en cours (Ctrl-C pour l''interrompre)'].
    src := editor selectionOrLine.
    text := src.
    kind := evalKind.
    evalKind := nil.
    self noteVariablesOf: src.
    self checkBeforeEvaluating: src from: (editor hasSelection ifTrue: [editor selectionRange at: 1] ifFalse: [editor row]).
    src := aTransform value: src.
    window title: 'Workspace *'.
    start := Delay clock.
    job := ToolJob run: [ToolEval evaluate: src for: nil tee: true] in: desktop keeping: keep then: [:r |
      job := nil.
      window title: 'Workspace'.
      evalKind := kind.
      self recordEvaluation: text result: r micros: Delay clock - start.
      evalKind := nil.
      self show: r.
      self refreshVariables.
      aBlock value: r]
  ]
  show: r [
    (r at: 3) isEmpty ifFalse: [output appendLine: ((r at: 3) last value = 10 ifTrue: [(r at: 3) copyFrom: 1 to: (r at: 3) size - 1] ifFalse: [r at: 3])].
    (r at: 1) ifFalse: [
      output appendLine: 'Erreur : ', (r at: 2).
      desktop message: 'Erreur : ', (r at: 2)].
    output keepLast: 500
  ]
  doIt [ evalKind := #doIt. self evaluate: [:r | ] ]
  printIt [ evalKind := #printIt. self evaluate: [:r | self printResult: r] ]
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
  inspectIt [ evalKind := #inspectIt. self evaluate: [:r | (r at: 1) ifTrue: [Inspector inspect: (r at: 2) in: desktop]] ]
  "évalue la sélection (ou la ligne) sous le profileur : rapport dans la sortie, profil ouvert dans
   la visionneuse du bureau (ProfileViewer, 95-profiletool.st) s'il y en a une"
  "Déboguer : le texte démarre arrêté à sa première ligne dans le débogueur (99-debugger.st)"
  debugIt [
    evalKind := #debugIt.
    self
      evaluate: [:r | ]
      transform: [:s | '(Smalltalk at: #Debugger) debug: [' , s , (String with: (Character value: 10)) , ']']
  ]
  profileIt [
    evalKind := #profileIt.
    self
      evaluate: [:r | (r at: 1) ifTrue: [self showProfile: (r at: 2)]]
      transform: [:s | 'Profiler spyOn: [' , s , ']']
  ]
  showProfile: aResult [
    output appendText: (aResult reportTop: 10 threshold: 20).
    output keepLast: 500.
    desktop message: 'Profil : ' , aResult samples printString , ' échantillons, ' , aResult total printString , ' instructions'.
    (Smalltalk at: #ProfileViewer ifAbsent: [nil]) ifNotNil: [:v | v openIn: desktop on: aResult]
  ]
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

Application subclass: TranscriptTool [
  | view |
  TranscriptTool class >> appName [ ^'Transcript' ]
  TranscriptTool class >> appDescription [ ^'sortie du Transcript pendant le bureau' ]
  TranscriptTool class >> appCategory [ ^'Développement' ]
  TranscriptTool class >> isSingleInstance [ ^true ]
  TranscriptTool class >> defineActions: a [
    super defineActions: a.
    (a name: #clear label: 'Effacer' do: [:t | t clear]) category: 'Édition'
  ]
  "la fenêtre du Transcript (instance unique : ramenée au premier plan si elle est ouverte)"
  TranscriptTool class >> openIn: aDesktop [ ^(self launchIn: aDesktop) mainWindow ]
  start [
    view := TranscriptView new.
    view desktop: desktop.
    (self open: view title: 'Transcript') menuBlock: [self contextMenuEntries]
  ]
  clear [ desktop transcript reset. view sync ]
]

"--- Inspector : champs à gauche, valeur à droite, évaluation (self = l'objet) en bas.
 Entrée / clic sur le champ sélectionné = l'inspecter ; ← ou Backspace dans la liste = revenir."
Application subclass: Inspector [
  | window object stack fields valueView input job inferredIvars |
  Inspector class >> appName [ ^'Inspecteur' ]
  Inspector class >> appDescription [ ^'champs d''un objet, évaluation avec self = l''objet' ]
  Inspector class >> appCategory [ ^'Développement' ]
  Inspector class >> defineActions: a [
    super defineActions: a.
    (a name: #diveField label: 'Inspecter le champ' do: [:i | i fields open]) category: 'Objet'.
    ((a name: #back label: 'Revenir' do: [:i | i back]) category: 'Objet'; yourself)
      enabled: [:i | i window focusView == i fields].
    ((a name: #inferredTypes label: 'Types inférés des variables' do: [:i | i toggleInferredTypes]) category: 'Objet'; yourself)
      enabled: [:i | i window focusView == i fields].
    (a name: #browseClass label: 'Navigateur sur la classe' do: [:i | i browseClass]) category: 'Objet'
  ]
  Inspector class >> defineKeys: k [
    super defineKeys: k.
    #(#('Left' #back) #('Backspace' #back) #('t' #inferredTypes)) do: [:p | k bind: (p at: 1) to: (p at: 2)]
  ]
  "sans objet à inspecter : nil"
  start [ self setStack. self open: nil ]
  browseClass [ (Browser openIn: desktop) selectClass: object class ]
  "libellé d'un champ, texte de sa valeur, types inférés (94-typestools.st : types des variables)"
  fieldLabel: anAssociation [ ^anAssociation key ]
  fieldText: anAssociation [ ^ToolEval print: anAssociation value ]
  toggleInferredTypes [ ]
  Inspector class >> inspect: anObject in: aDesktop [ ^self runNew: [:app | app attachTo: aDesktop; setStack; open: anObject] in: aDesktop ]
  setStack [ stack := OrderedCollection new ]
  object [ ^object ]
  window [ ^window ]
  fields [ ^fields ]
  valueView [ ^valueView ]
  input [ ^input ]
  stack [ ^stack ]
  open: anObject [
    | top split |
    fields := ListView new.
    fields displayBlock: [:a | self fieldLabel: a].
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
    window := self open: split title: 'Inspecteur'.
    window menuBlock: [self contextMenuEntries].
    self show: anObject.
    window focusView: fields.
    ^self
  ]
  "champs : self, variables d'instance nommées, éléments indexés (500 au plus)"
  fieldsOf: o [
    | r names n |
    r := OrderedCollection new.
    r add: (Association key: 'self' value: o).
    "mandataire (promesse, référence lointaine, membrane) : ses propres champs, sans rien envoyer à
     ce qu'il désigne"
    (o class includesSelector: #inspectorFields) ifTrue: [r addAll: o inspectorFields. ^r].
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
    inferredIvars := nil.
    fields items: (self fieldsOf: object).
    fields selection: 1.
    self showField: fields selectedItem.
    window title: 'Inspecteur : ', (ToolEval print: object class max: 40).
    desktop invalidate
  ]
  showField: a [ a isNil ifFalse: [valueView text: (self fieldText: a)] ]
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
]

"--- liste de méthodes (senders, implementors) avec leur source éditable"
Application subclass: MethodList [
  | window list source notes |
  MethodList class >> appName [ ^'Liste de méthodes' ]
  MethodList class >> appDescription [ ^'senders, implementors, résultats : méthodes et leur source éditable' ]
  MethodList class >> appCategory [ ^'Développement' ]
  MethodList class >> defineActions: a [
    super defineActions: a.
    (a name: #accept label: 'Compiler' do: [:m | m accept]) category: 'Méthode'.
    (a name: #browseClass label: 'Navigateur de la classe' do: [:m | m source codeNavigation: 98]) category: 'Code'; shortcutText: 'Ctrl-B'.
    (a name: #implementors label: 'Implementors' do: [:m | m source codeNavigation: 109]) category: 'Code'; shortcutText: 'Ctrl-M'.
    (a name: #senders label: 'Senders' do: [:m | m source codeNavigation: 110]) category: 'Code'; shortcutText: 'Ctrl-N'
  ]
  MethodList class >> defineKeys: k [ super defineKeys: k. k bind: 'Ctrl-S' to: #accept ]
  start [ self openIn: desktop title: 'Méthodes' methods: #() ]
  typeMapFor: aString [ ^nil ]
  "problèmes de types ajoutés au message de compilation (94-typestools.st)"
  typeText: aMethodMirror [ ^'' ]
  MethodList class >> openIn: aDesktop title: aString methods: aCollection [
    ^self openIn: aDesktop title: aString methods: aCollection notes: nil
  ]
  "notes : Dictionary miroir de méthode -> textes, affichés après la méthode (problèmes d'un modèle)"
  MethodList class >> openIn: aDesktop title: aString methods: aCollection notes: aDictionary [
    ^self runNew: [:app | (app setNotes: aDictionary) openIn: aDesktop title: aString methods: aCollection] in: aDesktop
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
    self attachTo: aDesktop.
    list := ListView new.
    list displayBlock: [:m | m printString , (self noteFor: m)].
    list onSelect: [:m | source text: (m isNil ifTrue: [''] ifFalse: [m sourceString])].
    source := TextView new.
    source highlight: true.
    source typeSource: [:v | self typeMapFor: v text].
    split := SplitView vertical: (Array with: list with: source).
    split weights: #(1 2).
    window := self open: split title: aString.
    window menuBlock: [self contextMenuEntries].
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
    desktop message: 'Compilé : ', new printString , (self typeText: new).
    ^new
  ]
]

Eval [
  Application register: Workspace.
  Application register: Browser.
  Application register: TranscriptTool.
  Application register: ShellTool
]
