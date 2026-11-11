"Noyau : outils du bureau — Workspace, Transcript, Inspector, Browser (navigateur de classes),
 MethodList (senders / implementors), ShellTool (shells multiples). Chaque outil ouvre une fenêtre
 avec Desktop>>open:title: ; ils sont enregistrés dans le menu principal (Desktop registerTool:)."

String extend [
  "sans les séquences d'échappement ANSI (CSI ... final)"
  withoutAnsi [
    | s i n c |
    (self indexOf: (Character value: 27)) = 0 ifTrue: [^self].
    s := WriteStream on: (String new: self size).
    i := 1. n := self size.
    [i <= n] whileTrue: [
      c := self at: i.
      (c value = 27 and: [i < n and: [(self at: i + 1) = $[]])
        ifTrue: [
          i := i + 2.
          [i <= n and: [((self at: i) value between: 64 and: 126) not]] whileTrue: [i := i + 1].
          i := i + 1]
        ifFalse: [s nextPut: c. i := i + 1]].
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

"--- Browser : classes (hiérarchie) | côté instance/classe | sélecteurs, source en dessous.
 Ctrl-S compile le texte dans la classe (côté) choisie ; menu : supprimer, senders, implementors.
 Il travaille sur un environnement de miroirs (93-mirror.st) : le système vivant par défaut,
 openIn:on: pour un autre (titre « Navigateur : nom »). current = miroir de la classe choisie."
Object subclass: Browser [
  | desktop window classList sideList selList source current isMeta env problemList changesTool lastBootstrap |
  Browser class >> openIn: aDesktop [ ^self openIn: aDesktop on: LiveEnvironment default ]
  Browser class >> openIn: aDesktop on: anEnvironment [ ^aDesktop sync: [self new openIn: aDesktop on: anEnvironment] ]
  environment [ ^env ]
  "dernière liste de problèmes ouverte par verifyModel (MethodList), nil si aucune"
  problemList [ ^problemList ]
  window [ ^window ]
  classList [ ^classList ]
  sideList [ ^sideList ]
  selList [ ^selList ]
  source [ ^source ]
  current [ ^current ]
  "miroir de la classe choisie, côté instance ou côté classe"
  target [ current isNil ifTrue: [^nil]. ^isMeta ifTrue: [current classSide] ifFalse: [current] ]
  openIn: aDesktop on: anEnvironment [
    | top split |
    desktop := aDesktop.
    env := anEnvironment.
    isMeta := false.
    classList := ListView new.
    classList displayBlock: [:a | (String new: a value * 2 withAll: (Character value: 32)), a key name].
    classList onSelect: [:a | self classSelected: (a isNil ifTrue: [nil] ifFalse: [a key])].
    sideList := ListView new.
    sideList items: #('instance' 'classe').
    sideList onSelect: [:s | isMeta := s = 'classe'. self refreshSelectors].
    selList := ListView new.
    selList onSelect: [:sel | self selectorSelected: sel].
    source := TextView new.
    source highlight: true.
    top := SplitView horizontal: (Array with: classList with: sideList with: selList).
    top weights: #(3 -9 3).
    split := SplitView vertical: (Array with: top with: source).
    split weights: #(2 3).
    window := desktop open: split title: (env isLive ifTrue: ['Navigateur'] ifFalse: ['Navigateur : ' , env name]).
    window onKey: [:ev | self handleKey: ev].
    window menuBlock: [self menuEntries].
    classList items: self hierarchy.
    sideList selection: 1.
    window focusView: classList.
    ^self
  ]
  "classes en ordre hiérarchique : Associations miroir de classe -> profondeur"
  hierarchy [
    | all kids roots r |
    all := env classes.
    kids := Dictionary new.
    roots := OrderedCollection new.
    all do: [:c | kids at: c put: OrderedCollection new].
    all do: [:c |
      (c superclass isNil or: [(kids includesKey: c superclass) not])
        ifTrue: [roots add: c]
        ifFalse: [(kids at: c superclass) add: c]].
    r := OrderedCollection new.
    roots do: [:c | self add: c depth: 0 kids: kids into: r].
    ^r
  ]
  add: c depth: d kids: kids into: r [
    r add: c -> d.
    (kids at: c ifAbsent: [#()]) do: [:k | self add: k depth: d + 1 kids: kids into: r]
  ]
  "choisit une classe : miroir, ou classe du système (cherchée par son nom dans l'environnement)"
  selectClass: aClassOrMirror [
    | m items |
    m := aClassOrMirror isClassMirror
      ifTrue: [aClassOrMirror]
      ifFalse: [env classNamed: aClassOrMirror instanceClass name asString].
    m isNil ifTrue: [^self].
    (aClassOrMirror isClassMirror not and: [aClassOrMirror isMeta]) ifTrue: [m := m classSide].
    items := classList items.
    1 to: items size do: [:i | (items at: i) key = m instanceSide ifTrue: [classList selection: i]].
    m isMeta ifTrue: [sideList selection: 2]
  ]
  classSelected: aMirror [
    current := aMirror.
    self refreshSelectors.
    selList selection: 0.
    source text: self definition
  ]
  definition [
    | s |
    current isNil ifTrue: [^''].
    s := WriteStream on: (String new: 64).
    s nextPutAll: (current superclass isNil ifTrue: ['nil'] ifFalse: [current superclass name]);
      nextPutAll: ' subclass: '; nextPutAll: current name; nextPutAll: ' ['; nl.
    current instVarNames isEmpty ifFalse: [
      s nextPutAll: '  |'.
      current instVarNames do: [:n | s space; nextPutAll: n].
      s nextPutAll: ' |'; nl].
    current classVarNames do: [:n | s nextPutAll: '  '; nextPutAll: n; nextPutAll: ' := nil.'; nl].
    s nextPut: $].
    ^s contents
  ]
  refreshSelectors [
    | t sel |
    t := self target.
    sel := selList selectedItem.
    selList items: (t isNil ifTrue: [#()] ifFalse: [t selectors]).
    sel isNil ifFalse: [selList selectItem: sel]
  ]
  selectorSelected: aSymbol [
    aSymbol isNil ifTrue: [^source text: self definition].
    source text: (self target sourceAt: aSymbol)
  ]
  "le texte est-il une définition de classe (Super subclass: Nom [ … ]) ? l'élément analysé
   (voir ModelEnvironment class>>primParse:) ou nil"
  definitionItem: aString [
    | items |
    items := ModelEnvironment primParse: aString.
    (items size = 1 and: [((items at: 1) at: 1) == #class and: [((items at: 1) at: 2) = 0]]) ifFalse: [^nil].
    ^items at: 1
  ]
  "une définition crée ou modifie la classe : dans un modèle (le modèle seul change) ou dans le
   système vivant (Deployer : création, variables de classe, changement de forme avec migration des
   instances, après vérification) ; renvoie le miroir de la classe ou nil"
  acceptDefinition: item [
    | failed name existed |
    (item at: 7) isEmpty ifFalse: [desktop message: 'Une définition ne contient pas de méthodes (Ctrl-S sur chaque méthode)'. ^nil].
    (item at: 3) isNil ifTrue: [desktop message: 'Superclasse nécessaire'. ^nil].
    name := item at: 4.
    existed := (env classNamed: name) notNil.
    failed := env isLive
      ifTrue: [self defineLive: item]
      ifFalse: [self defineInModel: item].
    failed isNil ifFalse: [desktop message: failed. ^nil].
    classList items: self hierarchy.
    self selectClass: (env classNamed: name).
    selList selection: 0.
    desktop message: (existed ifTrue: ['Classe modifiée : '] ifFalse: ['Classe créée : ']) , name.
    ^env classNamed: name
  ]
  "nil si réussi, sinon le message"
  defineLive: item [
    | failed |
    failed := nil.
    [Deployer new defineClass: (item at: 4) superclass: (item at: 3) instVarNames: (item at: 5)
       classVars: ((item at: 6) collect: [:p | (p at: 1) -> (p at: 2)])]
      on: DeployError do: [:e | failed := e messageText].
    ^failed isNil ifTrue: [nil] ifFalse: ['Refusé : ' , failed]
  ]
  defineInModel: item [
    | c failed name existing oldVars |
    (env respondsTo: #defineClass:superclass:instVarNames:classVarNames:unit:)
      ifFalse: [^'Cet environnement ne sait pas définir de classes'].
    name := item at: 4.
    existing := env modelClassNamed: name.
    oldVars := existing isNil ifTrue: [#()] ifFalse: [existing classVarNames].
    failed := nil.
    c := [env defineClass: name superclass: (item at: 3) instVarNames: (item at: 5)
            classVarNames: ((item at: 6) collect: [:p | p at: 1]) unit: name , '.st']
      on: ModelError do: [:e | failed := e messageText. nil].
    failed isNil ifFalse: [^'Erreur : ' , failed].
    "valeur initiale des seules nouvelles variables de classe (la définition affichée montre nil)"
    (item at: 6) do: [:p |
      (oldVars includes: (p at: 1)) ifFalse: [c addClassVar: (p at: 1) init: (p at: 2)]].
    ^nil
  ]
  "supprime la classe choisie (confirmation) : système vivant (Deployer : sans sous-classes, pas du
   runtime) ou modèle"
  removeClassSelected [
    | n |
    current isNil ifTrue: [^desktop message: 'Choisir une classe'].
    n := current instanceSide name.
    desktop confirm: 'Supprimer la classe ' , n , ' ?' then: [:ok | ok ifTrue: [self removeClassNamed: n]]
  ]
  removeClassNamed: n [
    | failed |
    failed := nil.
    env isLive
      ifTrue: [[Deployer new removeClass: (Smalltalk at: n)] on: DeployError do: [:e | failed := e messageText]]
      ifFalse: [
        (env respondsTo: #removeClassNamed:)
          ifTrue: [env removeClassNamed: n]
          ifFalse: [failed := 'cet environnement ne sait pas supprimer de classes']].
    failed isNil ifFalse: [^desktop message: 'Refusé : ' , failed].
    current := nil.
    classList items: self hierarchy.
    source text: ''.
    desktop message: 'Classe supprimée : ' , n
  ]
  "compile le texte source dans la cible (ou applique une définition de classe) ; renvoie le miroir
   de la méthode (ou de la classe) ou nil"
  accept [
    | t m err item |
    item := self definitionItem: source text.
    item isNil ifFalse: [^self acceptDefinition: item].
    t := self target.
    t isNil ifTrue: [desktop message: 'Choisir une classe'. ^nil].
    err := nil.
    m := t compile: source text ifFail: [:e | err := e. nil].
    err isNil ifFalse: [desktop message: 'Erreur : ', err messageText. ^nil].
    self refreshSelectors.
    selList selectItem: m selector.
    desktop message: 'Compilé : ', m printString , (self warningText: m warnings).
    ^m
  ]
  warningText: names [
    | s first |
    names isEmpty ifTrue: [^''].
    s := WriteStream on: (String new: 32).
    first := true.
    names do: [:n | first ifFalse: [s nextPutAll: ', ']. first := false. s nextPutAll: n].
    ^' (attention : ' , s contents , (names size = 1 ifTrue: [' inconnu)'] ifFalse: [' inconnus)'])
  ]
  "vérifie tout le modèle (dans un processus de calcul : le bureau reste disponible) ; la liste des
   méthodes en erreur ou avec des avertissements s'ouvre ensuite"
  verifyModel [
    (env respondsTo: #verify) ifFalse: [^desktop message: 'Rien à vérifier : système vivant'].
    desktop message: 'Vérification du modèle…'.
    ToolJob run: [[env verify] on: Error do: [:e | 'Erreur : ' , e messageText]] in: desktop then: [:problems | self showProblems: problems]
  ]
  "changements du modèle par rapport au système vivant (calcul par ToolJob), dans un ChangesTool"
  showDifferences [
    (env isLive or: [(env respondsTo: #verify) not]) ifTrue: [^desktop message: 'Pas de modèle à comparer'].
    desktop message: 'Comparaison avec le système vivant…'.
    ToolJob run: [[ChangeList from: LiveEnvironment default to: env] on: Error do: [:e | 'Erreur : ' , e messageText]]
      in: desktop then: [:r | self showChanges: r]
  ]
  "écrit le modèle dans un répertoire et démarre ce noyau dans un processus séparé (Bootstrap,
   calcul par ToolJob) ; le compte rendu s'ouvre dans une fenêtre"
  bootstrap [
    (env isLive or: [(env respondsTo: #writeTo:) not]) ifTrue: [^desktop message: 'Pas de modèle à écrire'].
    desktop prompt: 'Répertoire du nouveau noyau :' initial: 'bootstrap' then: [:p |
      p isEmpty ifFalse: [self bootstrapIn: p]]
  ]
  bootstrapIn: aPath [
    | b |
    b := (Bootstrap on: env) directory: aPath; yourself.
    desktop message: 'Bootstrap : écriture et démarrage du noyau…'.
    ToolJob run: [[b run. b] on: Error do: [:e | 'Erreur : ' , e messageText]] in: desktop then: [:r | self showBootstrap: r]
  ]
  "dernier compte rendu de bootstrap (Bootstrap), nil si aucun"
  lastBootstrap [ ^lastBootstrap ]
  showBootstrap: r [
    | v |
    (r isKindOf: String) ifTrue: [^desktop message: r].
    lastBootstrap := r.
    v := TextView new.
    v text: r report.
    v readOnly: true.
    desktop open: v title: 'Bootstrap : ' , (r succeeded ifTrue: ['réussi'] ifFalse: ['échec']).
    desktop message: (r succeeded ifTrue: ['Bootstrap réussi'] ifFalse: ['Bootstrap en échec (code ' , r status printString , ')'])
  ]
  "dernière fenêtre de différences (ChangesTool), nil si aucune"
  changesTool [ ^changesTool ]
  showChanges: aChangeList [
    (aChangeList isKindOf: String) ifTrue: [^desktop message: aChangeList].
    (aChangeList isKindOf: ChangeList) ifFalse: [^desktop message: 'Comparaison interrompue'].
    aChangeList isEmpty ifTrue: [^desktop message: 'Aucune différence avec le système vivant'].
    changesTool := ChangesTool openIn: desktop changes: aChangeList
      title: 'Différences : ' , env name , ' (' , aChangeList size printString , ')'.
    desktop message: aChangeList size printString , ' changement(s)'
  ]
  showProblems: problems [
    | notes ms |
    (problems isKindOf: String) ifTrue: [^desktop message: problems].
    (problems isKindOf: Collection) ifFalse: [^desktop message: 'Vérification interrompue'].
    problems isEmpty ifTrue: [^desktop message: 'Modèle vérifié : aucun problème'].
    notes := Dictionary new.
    ms := OrderedCollection new.
    problems do: [:a |
      (notes includesKey: a key) ifFalse: [ms add: a key].
      (notes at: a key ifAbsentPut: [OrderedCollection new]) add: a value].
    problemList := MethodList openIn: desktop title: 'Problèmes du modèle (' , ms size printString , ')' methods: ms notes: notes.
    desktop message: problems size printString , ' problème(s) dans ' , ms size printString , ' méthode(s)'
  ]
  removeSelected [
    | sel |
    sel := selList selectedItem.
    sel isNil ifTrue: [^self].
    self target removeSelector: sel.
    self refreshSelectors.
    source text: self definition.
    desktop message: 'Supprimé : ', sel
  ]
  sendersOfSelected [
    | sel |
    sel := selList selectedItem.
    sel isNil ifFalse: [MethodList openIn: desktop title: 'Senders de ', sel methods: (env sendersOf: sel)]
  ]
  implementorsOfSelected [
    | sel |
    sel := selList selectedItem.
    sel isNil ifFalse: [MethodList openIn: desktop title: 'Implementors de ', sel methods: (env implementorsOf: sel)]
  ]
  menuEntries [
    | r |
    r := OrderedCollection new.
    r add: 'Accepter (Ctrl-S)' -> [self accept];
      add: 'Nouvelle méthode' -> [self newMethod].
    r add: 'Nouvelle classe' -> [self newClass].
    env isLive ifFalse: [
      r add: 'Vérifier le modèle' -> [self verifyModel];
        add: 'Différences avec le système vivant' -> [self showDifferences];
        add: 'Bootstrap (écrire et essayer)…' -> [self bootstrap]].
    r add: 'Supprimer la méthode' -> [self removeSelected];
      add: 'Supprimer la classe…' -> [self removeClassSelected];
      add: 'Senders' -> [self sendersOfSelected];
      add: 'Implementors' -> [self implementorsOfSelected];
      add: 'Enregistrer la classe (fileOut)' -> [self fileOutCurrent].
    env isLive ifTrue: [
      r add: 'Copie du système (modèle)' -> [self openModelCopy];
        add: 'Ouvrir un changeset…' -> [self openChangeset]].
    ^r asArray
  ]
  "modèle de méthode dans le panneau (Ctrl-S l'ajoute à la classe choisie)"
  newMethod [
    current isNil ifTrue: [^desktop message: 'Choisir une classe'].
    selList selection: 0.
    source text: 'nouvelleMethode [
  ^self
]'.
    window focusView: source
  ]
  "modèle de définition de classe (sous-classe de la classe choisie)"
  newClass [
    selList selection: 0.
    source text: (current isNil ifTrue: ['Object'] ifFalse: [current instanceSide name]) , ' subclass: NouvelleClasse [
]'.
    window focusView: source
  ]
  "ouvre un changeset enregistré (commandes Changes) dans un ChangesTool"
  openChangeset [
    desktop prompt: 'Changeset à ouvrir :' initial: 'changes.st' then: [:p |
      p isEmpty ifFalse: [ChangesTool openIn: desktop file: p]]
  ]
  "Browser sur une copie du système vivant (les modifications restent dans la copie)"
  openModelCopy [ ^Browser openIn: desktop on: ModelEnvironment fromLive ]
  "écrit la classe courante dans Nom.st (répertoire courant du processus)"
  fileOutCurrent [
    | p |
    current isNil ifTrue: [^desktop message: 'Choisir une classe'].
    p := current fileOut.
    desktop message: 'Enregistré : ', (Fs absolute: p)
  ]
  handleKey: ev [
    ((Key ctrl: ev) and: [(Key code: ev) = 115]) ifTrue: [self accept. ^true].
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
TextView subclass: OutputView [
  canFocus [ ^false ]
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
  "Ctrl-C pendant une commande : l'interrompre"
  handleKey: ev [
    ((Key ctrl: ev) and: [(Key code: ev) = 99 and: [self isRunning]]) ifTrue: [job interrupt. ^true].
    ^false
  ]
  titleString [ ^'Shell ', number printString, (cwd isNil ifTrue: [''] ifFalse: [' ', cwd]) ]
  prompt [ ^cwd isNil ifTrue: ['st> '] ifFalse: ['st:', cwd, '> '] ]
  "la commande tourne dans un processus à part, dans le répertoire du shell (cwd du processus)"
  run: line [
    | dir |
    self isRunning ifTrue: [^desktop message: 'Commande en cours (Ctrl-C pour l''interrompre)'].
    output appendLine: self prompt, line.
    line isEmpty ifTrue: [^self].
    line = ':clear' ifTrue: [output text: ''. ^self].
    dir := cwd.
    job := ToolJob run: [| r |
        dir isNil ifFalse: [[Fs chdir: dir] on: Error do: [:e | ]].
        "sortie au fil de l'eau : Transcript et programmes lancés par run (Fs echoing)"
        Processor activeProcess environment at: #liveOutput put: true.
        r := ToolEval evaluate: line for: nil live: (ShellOutput on: self).
        "le texte du résultat dépend du processus (ex. pwd) : calculé ici, pas dans l'interface"
        Array with: r with: Fs cwdOrNil with: (self resultText: r)]
      in: desktop
      keeping: keep
      then: [:a | job := nil. self show: (a at: 1) text: (a at: 3) cwd: (a at: 2)]
  ]
  resultText: r [
    (r at: 1) ifFalse: [^'Erreur : ', (r at: 2)].
    (r at: 2) isSilentResult ifTrue: [^nil].
    ^'=> ', ([(r at: 2) shellString] on: Error do: [:e | ToolEval print: (r at: 2)]) withoutAnsi
  ]
  "texte reçu pendant la commande (dans l'interface) : sur une nouvelle ligne après le prompt"
  appendLive: aString first: isFirst [
    isFirst ifTrue: [output appendLine: aString] ifFalse: [output appendText: aString].
    output keepLast: 2000
  ]
  "ligne de résultat, sans ligne vide si la sortie au fil de l'eau finissait par un saut de ligne"
  appendResult: aString [
    output lines last isEmpty
      ifTrue: [output appendText: aString]
      ifFalse: [output appendLine: aString]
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
