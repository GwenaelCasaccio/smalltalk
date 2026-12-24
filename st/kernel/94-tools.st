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
  "ligne d'un shell (REPL, shell du bureau) : les commandes !…! sont réécrites (ShellSyntax) avant
   l'évaluation ; une commande non fermée est une erreur de la ligne"
  ToolEval class >> evaluateShell: aLine for: anObject live: aStream [
    | src |
    src := [ShellSyntax expand: aLine] on: ShellSyntaxError do: [:e | ^Array with: false with: e messageText with: '' with: nil].
    ^self evaluate: src for: anObject live: aStream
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
  ToolEval class >> debug: anException [ ^Debugger handle: anException ]
  "printString qui ne lève jamais d'erreur, tronqué à n caractères"
  ToolEval class >> print: anObject max: n [
    | s |
    "un mandataire est décrit par son miroir : afficher ne le déclenche pas (#264)"
    s := (LiveObjectMirror isProxy: anObject)
      ifTrue: [LiveObjectMirror describeProxy: anObject]
      ifFalse: [[anObject printString] on: Error do: [:e | '<erreur d''affichage : ', e messageText, '>']].
    s := s withoutAnsi.
    ^s size > n ifTrue: [(s copyFrom: 1 to: n), '…'] ifFalse: [s]
  ]
  ToolEval class >> print: anObject [ ^self print: anObject max: 100000 ]
]

"Évaluation dans un bac à sable (plan des applications en vats légers, étape 6) : le texte est
 compilé contre la vue d'un vat léger (sa table de symboles : code d'un vat, jamais servi par une
 capacité) et exécuté dans un de ses tours ; la valeur est affichée dans le vat (son printOn: est
 du code du vat) ; rend #(ok résultat sortie) comme ToolEval. Interrompre l'appelant arrête le vat
 (une boucle sans fin n'y reste pas) : l'appelant en crée un autre."
Object subclass: SandboxEval [
  | text |
  SandboxEval class >> text: aString [ ^self new setText: aString ]
  setText: aString [ text := aString ]
  printOn: aStream [ aStream nextPutAll: text ]
  "vat neuf pour un bac à sable (vue standard), démarré : seulement depuis l'hôte (un vat ne crée
   ni ne démarre de vat)"
  SandboxEval class >> newVat [ | v | v := Vat light: 'bac à sable'. v run: [nil]. ^v ]
  "arrête le vat : par l'hôte (le compositeur) si l'appelant est dans un vat"
  SandboxEval class >> stopVat: aVat [
    | app |
    Processor activeProcess vat isNil ifTrue: [^aVat stop].
    app := Application current.
    (app notNil and: [app desktop notNil]) ifTrue: [app desktop deferUI: [aVat stop]]
  ]
  SandboxEval class >> evaluate: aString in: aVat [
    | p r ok |
    "compilé et exécuté dans un tour du vat (turn: : l'appelant peut être le calcul d'un Workspace
     placé dans un vat ; compiler contre la table d'un vat n'est permis que dans ce vat) ; le bloc,
     code de l'hôte, s'exécute dans le vat du bac à sable avec ses refus"
    p := aVat turn: [| m v |
      m := Compiler compile: aString for: nil view: aVat view bindings symbols: aVat symbols.
      v := m valueWithReceiver: nil.
      Array with: ([v printString] on: Error do: [:e | '<erreur d''affichage : ' , (ToolEval describe: e) , '>'])].
    "(l'erreur est rattrapée à l'intérieur : un retour à travers ifCurtailed: arrêterait le vat)"
    ok := true.
    r := [[p wait] on: Error do: [:e | ok := false. e return: e]] ifCurtailed: [self stopVat: aVat].
    ok ifFalse: [^Array with: false with: ((r isKindOf: BrokenPromise) ifTrue: [ToolEval describe: r reason] ifFalse: [ToolEval describe: r]) with: ''].
    ^Array with: true with: (self text: r first) with: ''
  ]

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
    "les droits de l'application qui le lance (placée dans un vat : son processus n'a pas le grant: de
     la file)"
    process := [result := Application granted: aBlock. self finishedSignaling: done] newProcess.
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

"--- volet de l'historique du Workspace : titre, filtre, liste des évaluations de la session (ou des
 textes évalués dans toutes les sessions) ; Entrée insère le texte dans l'éditeur, Alt-Entrée le
 réévalue, Ctrl-T passe de la session à toutes les sessions"
NavList subclass: WorkspaceHistoryList [
  | onEvaluate onToggle |
  onEvaluate: aBlock [ onEvaluate := aBlock ]
  onToggle: aBlock [ onToggle := aBlock ]
  handleKey: ev [
    (ev = (Key withAlt: Key enter) and: [onEvaluate notNil]) ifTrue: [
      self selectedItem isNil ifFalse: [onEvaluate value: self selectedItem]. ^true].
    (ev = (Key withCtrl: $t value) and: [onToggle notNil]) ifTrue: [onToggle value. ^true].
    ^super handleKey: ev
  ]
]

View subclass: WorkspaceHistoryPane [
  | filter list title |
  initView [
    super initView.
    title := 'Historique'.
    filter := Input new.
    filter placeholder: 'filtrer…'.
    filter parent: self.
    list := WorkspaceHistoryList new.
    list parent: self
  ]
  filter [ ^filter ]
  list [ ^list ]
  title [ ^title ]
  title: aString [ title := aString. self invalidate ]
  children [ ^Array with: filter with: list ]
  layout [
    filter bounds: (Rect x: 0 y: 1 width: bounds width height: 1).
    list bounds: (Rect x: 0 y: 2 width: bounds width height: (bounds height - 2 max: 0))
  ]
  drawOn: c [
    | a |
    a := (list hasFocus or: [filter hasFocus]) ifTrue: [self theme titleFocus] ifFalse: [self theme title].
    c fill: (Rect x: 0 y: 0 width: c width height: 1) attr: a.
    c text: title x: 0 y: 0 width: c width attr: a.
    self drawChildrenOn: c
  ]
]

"--- cadre à une vue remplaçable (corps du Workspace : avec ou sans le volet des variables)"
"cadre du Workspace ; à l'écran natif (maquettes), une ligne d'information en haut : position du
 curseur et compilateur à gauche, état du brouillon à droite"
View subclass: WorkspaceFrame [
  | body workspace |
  body [ ^body ]
  body: aView [ body := aView. aView parent: self. bounds isNil ifFalse: [self layout] ]
  workspace: aWorkspace [ workspace := aWorkspace ]
  children [ ^Array with: body ]
  infoRows [ ^(workspace notNil and: [workspace showsInfoLine]) ifTrue: [1] ifFalse: [0] ]
  layout [ body isNil ifFalse: [body bounds: (Rect x: 0 y: self infoRows width: bounds width height: (bounds height - self infoRows max: 0))] ]
  drawOn: c [
    | a left right |
    self infoRows > 0 ifTrue: [
      a := c system: self theme status.
      c fill: (Rect x: 0 y: 0 width: c width height: 1) attr: a.
      left := workspace infoText.
      right := workspace draftText.
      c text: ' ' , left x: 0 y: 0 width: c width attr: a.
      (Utf8 columnsOf: left) + (Utf8 columnsOf: right) + 4 <= c width ifTrue: [
        c text: right x: c width - (Utf8 columnsOf: right) - 1 y: 0 attr: a]].
    self drawChildrenOn: c
  ]
]

"--- Workspace : éditeur de code + sortie. Ctrl-D do it, Ctrl-P print it, Ctrl-O / Alt-I inspect it ;
 l'évaluation tourne dans un processus à part (ToolJob) : Ctrl-C l'interrompt."
Application subclass: Workspace [
  | window editor output job keep vars frame main side varPane session history evalKind draftVersion
    histPane showVars showHist histAll forced private sandbox inSandbox hostEval hostAllowed |
  Workspace class >> appDescription [ ^'évaluer du code Smalltalk (do it, print it, inspect it, profile it)' ]
  Workspace class >> appCategory [ ^'Développement' ]
  Workspace class >> defineActions: a [
    super defineActions: a.
    "menus des maquettes : Fichier, Édition, Évaluer (évaluation, types et droits, navigation),
     Fenêtre (volets et historique, puis les actions des fenêtres du bureau natif)"
    (a name: #doIt label: 'Faire' do: [:w | w doIt]) category: 'Évaluer'.
    (a name: #printIt label: 'Afficher' do: [:w | w printIt]) category: 'Évaluer'.
    (a name: #inspectIt label: 'Inspecter' do: [:w | w inspectIt]) category: 'Évaluer'.
    (a name: #debugIt label: 'Déboguer' do: [:w | w debugIt]) category: 'Évaluer'.
    (a name: #profileIt label: 'Profiler' do: [:w | w profileIt]) category: 'Évaluer'.
    ((a name: #interrupt label: 'Interrompre' do: [:w | w interrupt]) category: 'Évaluer'; yourself) enabled: [:w | w isRunning].
    ((a name: #showVariables label: 'Variables (types)' do: [:w | w showVariables]) category: 'Évaluer'; yourself) startsGroup: true.
    ((a name: #sandbox label: 'Bac à sable' do: [:w | w toggleSandbox]) category: 'Évaluer'; yourself) checked: [:w | w isSandboxed].
    ((a name: #hostEval label: 'Hôte : évaluer avec ses droits…' do: [:w | w allowHostEvaluation])
      category: 'Évaluer'; yourself) visible: [:w | w canAskHostEvaluation].
    ((a name: #browseClass label: 'Navigateur de la classe' do: [:w | w editor codeNavigation: 98]) category: 'Évaluer'; shortcutText: 'Ctrl-B'; yourself) startsGroup: true.
    (a name: #implementors label: 'Implementors' do: [:w | w editor codeNavigation: 109]) category: 'Évaluer'; shortcutText: 'Ctrl-M'.
    (a name: #senders label: 'Senders' do: [:w | w editor codeNavigation: 110]) category: 'Évaluer'; shortcutText: 'Ctrl-N'.
    ((a name: #variablesPane label: 'Volet des variables' do: [:w | w toggleVariablesPane])
      category: 'Fenêtre'; yourself) checked: [:w | w showsVariablesPane].
    ((a name: #historyPane label: 'Volet de l''historique' do: [:w | w toggleHistoryPane])
      category: 'Fenêtre'; yourself) checked: [:w | w showsHistoryPane].
    ((a name: #keepHistory label: 'Garder l''historique' do: [:w | w toggleHistory])
      category: 'Fenêtre'; yourself) checked: [:w | EvalHistory enabled].
    ((a name: #historyScope label: 'Historique de toutes les sessions' do: [:w | w toggleHistoryScope])
      category: 'Fenêtre'; yourself) checked: [:w | w showsAllHistory].
    ((a name: #privateWindow label: 'Ne rien garder de cette fenêtre' do: [:w | w togglePrivate])
      category: 'Fenêtre'; yourself) checked: [:w | w isPrivate].
    (a name: #clearOutput label: 'Effacer la sortie' do: [:w | w output text: '']) category: 'Fenêtre'
  ]
  Workspace class >> defineKeys: k [
    super defineKeys: k.
    #(#('Ctrl-D' #doIt) #('Ctrl-P' #printIt) #('Ctrl-O' #inspectIt) #('Alt-I' #inspectIt) #('Alt-P' #profileIt) #('Alt-D' #debugIt)
      #('Ctrl-C' #interrupt) #('Alt-V' #variablesPane) #('Alt-H' #historyPane)) do: [:p | k bind: (p at: 1) to: (p at: 2)]
  ]
  start [ self openIn: desktop text: '' ]
  "--- bac à sable (plan des applications en vats légers, étape 6) : les évaluations vont dans un vat
   léger à la fenêtre (vue standard : ni globales du système à écrire, ni fichiers, ni compilation de
   classes ; ses objets restent d'un tour à l'autre dans le vat, pas ses variables de do-it) ; Print
   it et Do it seulement. Un Workspace placé dans un vat (Workspace placement: #vat) y est par défaut ;
   l'utilisateur peut lui rendre l'évaluation avec les droits de l'hôte (confirmation : capacité
   prise dans l'hôte au rattachement, servie à ses seules évaluations)"
  Workspace class >> sandboxIn: aDesktop [ ^self runNew: [:app | app openIn: aDesktop text: ''. app sandboxed: true. app] in: aDesktop ]
  isSandboxed [ ^inSandbox == true or: [inSandbox isNil and: [self class isIsolatedHere and: [hostAllowed ~~ true]]] ]
  sandboxed: aBoolean [
    inSandbox := aBoolean.
    aBoolean ifFalse: [self stopSandbox].
    window isNil ifFalse: [self updateTitle]
  ]
  toggleSandbox [
    (self isSandboxed not or: [self class placement ~~ #vat or: [hostAllowed == true]])
      ifFalse: [^self allowHostEvaluation].
    self sandboxed: self isSandboxed not.
    desktop message: (self isSandboxed ifTrue: ['Bac à sable : les évaluations vont dans un vat léger'] ifFalse: ['Évaluations dans le système'])
  ]
  "le vat du bac à sable, créé par l'hôte (le compositeur, si la fenêtre est elle-même dans un vat)"
  sandboxVat [
    (sandbox isNil or: [sandbox isDead]) ifTrue: [
      sandbox := (Processor activeProcess vat notNil and: [desktop notNil])
        ifTrue: [desktop syncUI: [SandboxEval newVat]]
        ifFalse: [SandboxEval newVat]].
    ^sandbox
  ]
  stopSandbox [
    | v |
    v := sandbox.
    sandbox := nil.
    (v isNil or: [v isDead]) ifTrue: [^self].
    (Processor activeProcess vat notNil and: [desktop notNil]) ifTrue: [^desktop deferUI: [v stop]].
    v stop
  ]
  prepareForVat: rootCapability [ hostEval isNil ifTrue: [hostEval := rootCapability attenuateTo: Capability kindNames] ]
  canAskHostEvaluation [ ^hostEval notNil and: [hostAllowed ~~ true] ]
  "powerbox : l'utilisateur rend à cette fenêtre l'évaluation avec les droits de l'hôte"
  allowHostEvaluation [
    hostEval isNil ifTrue: [^desktop message: 'Le Workspace est déjà dans le système'].
    desktop confirm: 'Évaluer dans le système, avec tous ses droits ?' then: [:ok |
      ok ifTrue: [hostAllowed := true. self sandboxed: false. desktop message: 'Évaluations dans le système']]
  ]
  "évalue src (ToolEval ou bac à sable) : dans le processus du calcul"
  runEvaluation: src [
    self isSandboxed ifTrue: [^SandboxEval evaluate: src in: self sandboxVat].
    (hostAllowed == true and: [hostEval notNil]) ifTrue: [^hostEval grant: [ToolEval evaluate: src for: self evaluationReceiver tee: true]].
    ^ToolEval evaluate: src for: self evaluationReceiver tee: true
  ]
  updateTitle [ window title: (self isSandboxed ifTrue: ['Workspace (bac à sable)'] ifFalse: ['Workspace']) ]
  "--- historique des évaluations (89-evalhistory.st) : une session par fenêtre, créée à la première
   évaluation (ou au premier brouillon non vide) ; nil si l'historique est coupé ou inutilisable"
  history [ private == true ifTrue: [^nil]. ^history ifNil: [EvalHistory default] ]
  "fenêtre privée : ni ses évaluations ni son brouillon ne sont gardés (mots de passe…) ; ce qui
   l'était déjà le reste (à effacer dans l'application Historique)"
  isPrivate [ ^private == true ]
  togglePrivate [
    private := self isPrivate not.
    desktop message: (private
      ifTrue: ['Fenêtre privée : rien n''est plus gardé dans l''historique']
      ifFalse: ['Fenêtre gardée dans l''historique']).
    self refreshHistory
  ]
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
  showsVariablesPane [ ^showVars == true ]
  "volet des variables relu (valeurs et libellés)"
  refreshVariables [
    varPane isNil ifTrue: [^self].
    varPane list displayBlock: [:n | self variableLabel: n].
    varPane list items: self variables asArray.
    varPane invalidate
  ]
  toggleVariablesPane [
    showVars := self showsVariablesPane not.
    showVars ifTrue: [self refreshVariables].
    self rebuildBody.
    showVars ifFalse: [window focusView: editor]
  ]
  "corps de la fenêtre : éditeur et sortie, avec à droite les volets montrés (variables, historique)"
  rebuildBody [
    | panes right |
    panes := OrderedCollection new.
    self showsVariablesPane ifTrue: [panes add: varPane].
    self showsHistoryPane ifTrue: [panes add: histPane].
    panes isEmpty
      ifTrue: [frame body: main]
      ifFalse: [
        right := panes size = 1 ifTrue: [panes first] ifFalse: [SplitView vertical: panes asArray].
        side := SplitView horizontal: (Array with: main with: right).
        side weights: #(3 1).
        frame body: side].
    desktop invalidate
  ]
  "--- volet de l'historique"
  historyPane [ ^histPane ]
  showsHistoryPane [ ^showHist == true ]
  showsAllHistory [ ^histAll == true ]
  toggleHistoryPane [
    showHist := self showsHistoryPane not.
    self rebuildBody.
    showHist
      ifTrue: [self refreshHistory. window focusView: histPane list]
      ifFalse: [window focusView: editor]
  ]
  toggleHistoryScope [ histAll := self showsAllHistory not. self refreshHistory ]
  "éléments du volet : EvalEntry de la session (la plus récente d'abord) ou EvalText de toutes les
   sessions (le plus récent d'abord), filtrés par le texte du filtre ; 200 au plus"
  historyItems [
    | h q r low |
    (h := self history) isNil ifTrue: [^#()].
    q := histPane filter text trimSeparators.
    self showsAllHistory ifTrue: [
      r := q isEmpty ifTrue: [h textsBy: #recent] ifFalse: [h search: q].
      ^r size > 200 ifTrue: [r copyFrom: 1 to: 200] ifFalse: [r]].
    session isNil ifTrue: [^#()].
    r := (h evalsOf: session) reverse.
    q isEmpty ifFalse: [
      low := q = q asLowercase.
      r := r select: [:e | (low ifTrue: [e text indexOfSubstringIgnoringCase: q] ifFalse: [e text indexOfSubstring: q]) > 0]].
    ^r size > 200 ifTrue: [r copyFrom: 1 to: 200] ifFalse: [r]
  ]
  "libellé : ✓ / ✗ / ■ (issue) et première ligne pour une évaluation, ×n pour un texte évalué
   plusieurs fois ; … si le texte a plusieurs lignes"
  historyLabel: anItem [
    | l s |
    l := anItem text splitLines.
    s := l isEmpty ifTrue: [''] ifFalse: [l first].
    l size > 1 ifTrue: [s := s , ' …'].
    (anItem isKindOf: EvalText) ifTrue: [
      ^anItem count > 1 ifTrue: [s , '  ×' , anItem count printString] ifFalse: [s]].
    ^(anItem status == #ok ifTrue: ['✓ '] ifFalse: [anItem status == #error ifTrue: ['✗ '] ifFalse: ['■ ']]) , s
  ]
  refreshHistory [
    | items |
    histPane isNil ifTrue: [^self].
    self showsHistoryPane ifFalse: [^self].
    items := [self historyItems] on: Error do: [:e | #()].
    histPane list displayBlock: [:x | self historyLabel: x].
    histPane list items: items.
    histPane title: (self history isNil
      ifTrue: [self isPrivate ifTrue: ['Historique (fenêtre privée)'] ifFalse: ['Historique (coupé)']]
      ifFalse: [(self showsAllHistory ifTrue: ['Historique : tout ('] ifFalse: ['Historique : session (']) , items size printString , ')'])
  ]
  "Entrée : le texte inséré dans l'éditeur, sur une ligne à lui"
  insertHistory: anItem [ self insertText: anItem text ]
  insertText: aString [
    | t |
    t := aString.
    editor currentLine trimSeparators isEmpty
      ifTrue: [editor row: editor row col: 0]
      ifFalse: [editor row: editor row col: editor currentLine size. t := (String with: (Character value: 10)) , t].
    editor insert: t.
    window focusView: editor
  ]
  "Alt-Entrée : le texte réévalué tel quel (l'éditeur n'est pas changé) ; résultat dans la sortie"
  evaluateHistory: anItem [
    forced := anItem text.
    evalKind := #printIt.
    self evaluate: [:r | (r at: 1) ifTrue: [
      output appendLine: '=> ' , (ToolEval print: (r at: 2) max: 2000).
      output keepLast: 500]]
  ]
  Workspace class >> openIn: aDesktop [ ^self openIn: aDesktop text: '' ]
  Workspace class >> openIn: aDesktop text: aString [ ^self runNew: [:app | app openIn: aDesktop text: aString] in: aDesktop ]
  "une session de l'historique rouverte : son brouillon, et ses évaluations suivantes y vont"
  Workspace class >> openIn: aDesktop session: anEvalSession [
    ^self runNew: [:app | app openIn: aDesktop text: anEvalSession draft. app session: anEvalSession id] in: aDesktop
  ]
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
    "à l'écran natif (maquettes) : l'éditeur seul, les résultats dans le texte ; la sortie s'ouvre
     dessous quand elle reçoit du texte"
    main := self isNativeDesktop ifTrue: [editor] ifFalse: [split].
    varPane := WorkspaceVariablesPane new.
    varPane list onOpen: [:n | Inspector inspect: (self valueOfVariable: n) in: desktop].
    self refreshVariables.
    histPane := WorkspaceHistoryPane new.
    histPane list onOpen: [:x | self insertHistory: x].
    histPane list onEvaluate: [:x | self evaluateHistory: x].
    histPane list onToggle: [self toggleHistoryScope].
    histPane filter on: #changed do: [:m | self refreshHistory].
    showVars := self isNativeDesktop not.
    frame := WorkspaceFrame new.
    frame workspace: self.
    self rebuildBody.
    window := self open: frame title: (self isSandboxed ifTrue: ['Workspace (bac à sable)'] ifFalse: ['Workspace']).
    window onClose: [:w | job isNil ifFalse: [job abort]. self stopSandbox. self saveDraft].
    draftVersion := editor version.
    window menuBlock: [self contextMenuEntries].
    window focusView: editor.
    ^self
  ]
  window [ ^window ]
  editor [ ^editor ]
  output [ ^output ]
  isRunning [ | j | j := job. ^j notNil and: [j isRunning] ]
  evaluationReceiver [ ^nil ]
  "évalue la sélection (ou la ligne) dans un processus à part ; la sortie va dans le panneau du bas ;
   aBlock reçoit #(ok valeur sortie) dans l'interface"
  evaluate: aBlock [ ^self evaluate: aBlock transform: [:s | s] ]
  "aTransform : texte réellement évalué (Profile it : le texte dans un bloc profilé)"
  evaluate: aBlock transform: aTransform [
    | src text kind start |
    self isRunning ifTrue: [^desktop message: 'Évaluation en cours (Ctrl-C pour l''interrompre)'].
    src := forced ifNil: [editor selectionOrLine].
    text := src.
    kind := evalKind.
    evalKind := nil.
    self noteVariablesOf: src.
    forced isNil ifTrue: [
      self checkBeforeEvaluating: src from: (editor hasSelection ifTrue: [editor selectionRange at: 1] ifFalse: [editor row])].
    forced := nil.
    src := aTransform value: src.
    window title: (self isSandboxed ifTrue: ['Workspace (bac à sable) *'] ifFalse: ['Workspace *']).
    start := Delay clock.
    job := ToolJob run: [self runEvaluation: src] in: desktop keeping: keep then: [:r |
      job := nil.
      self updateTitle.
      evalKind := kind.
      self recordEvaluation: text result: r micros: Delay clock - start.
      evalKind := nil.
      self refreshHistory.
      self show: r.
      self refreshVariables.
      aBlock value: r]
  ]
  show: r [
    (r at: 3) isEmpty ifFalse: [output appendLine: ((r at: 3) last value = 10 ifTrue: [(r at: 3) copyFrom: 1 to: (r at: 3) size - 1] ifFalse: [r at: 3])].
    (r at: 1) ifFalse: [
      output appendLine: 'Erreur : ', (r at: 2).
      desktop message: 'Erreur : ', (r at: 2)].
    output keepLast: 500.
    self showOutputIfNeeded
  ]
  "--- écran natif (maquettes)"
  showsInfoLine [ ^self isNativeDesktop ]
  infoText [
    ^'ligne ' , (editor row + 1) printString , ', col ' , (editor cursorColumn + 1) printString , '   compilateur Smalltalk'
  ]
  draftText [ ^draftVersion = editor version ifTrue: ['enregistré'] ifFalse: ['non enregistré'] ]
  "au natif, la sortie (cachée tant qu'elle est vide) s'ouvre sous l'éditeur à son premier texte"
  showOutputIfNeeded [
    (main == editor and: [output text notEmpty]) ifFalse: [^self].
    main := (SplitView vertical: (Array with: editor with: output)) weights: #(3 1); yourself.
    self rebuildBody
  ]
  doIt [ evalKind := #doIt. self evaluate: [:r | ] ]
  printIt [ evalKind := #printIt. self evaluate: [:r | self printResult: r] ]
  printResult: r [
    | s |
    (r at: 1) ifFalse: [^self].
    editor hasSelection
      ifTrue: [| range | range := editor selectionRange. editor clearSelection. editor row: (range at: 3) col: (range at: 4)]
      ifFalse: [editor row: editor row col: editor currentLine size].
    "au natif (maquettes) : le résultat sur la ligne suivante, « → valeur »"
    s := self isNativeDesktop
      ifTrue: [(String with: (Character value: 10)) , '→ ' , (ToolEval print: (r at: 2) max: 2000)]
      ifFalse: [' ', (ToolEval print: (r at: 2) max: 2000)].
    editor startSelection.
    editor insert: s.
    editor startSelection
  ]
  inspectIt [
    self isSandboxed ifTrue: [^desktop message: 'Pas dans le bac à sable (Print it, Do it)'].
    evalKind := #inspectIt. self evaluate: [:r | (r at: 1) ifTrue: [Inspector inspect: (r at: 2) in: desktop]]
  ]
  "évalue la sélection (ou la ligne) sous le profileur : rapport dans la sortie, profil ouvert dans
   la visionneuse du bureau (ProfileViewer, 95-profiletool.st) s'il y en a une"
  "Déboguer : le texte démarre arrêté à sa première ligne dans le débogueur (99-debugger.st)"
  debugIt [
    self isSandboxed ifTrue: [^desktop message: 'Pas dans le bac à sable (Print it, Do it)'].
    evalKind := #debugIt.
    self
      evaluate: [:r | ]
      transform: [:s | '(Smalltalk at: #Debugger) debug: [' , s , (String with: (Character value: 10)) , ']']
  ]
  profileIt [
    self isSandboxed ifTrue: [^desktop message: 'Pas dans le bac à sable (Print it, Do it)'].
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
  | desktop shown stamps stamped |
  desktop: aDesktop [ desktop := aDesktop. shown := -1. self readOnly: true ]
  sync [
    | t |
    t := desktop transcript.
    t size = shown ifFalse: [
      shown := t size.
      self text: (stamped == true ifTrue: [self stampedText: t contents] ifFalse: [t contents]).
      self keepLast: 1000.
      self moveToEnd]
  ]
  "à l'écran natif (maquettes), chaque ligne commence par l'heure où elle est apparue, en gris ;
   le niveau qui la suit (Avertissement, Erreur…) en rouge. Le texte du Transcript ne change pas :
   l'heure n'est que dans la vue"
  drawOn: c [
    c isDecorating = (stamped == true) ifFalse: [stamped := c isDecorating. shown := -1].
    self sync.
    super drawOn: c.
    stamped == true ifTrue: [self drawStampsOn: c]
  ]
  TranscriptView class >> levels [ ^#('Avertissement' 'Erreur' 'Warning' 'Error') ]
  "le texte avec l'heure des lignes (une heure par ligne non vide, notée à sa première apparition ;
   un Transcript vidé recommence)"
  stampedText: aString [
    | lines out now i |
    lines := OrderedCollection new.
    i := 1.
    [i <= aString size] whileTrue: [ | j |
      j := aString indexOf: Character nl startingAt: i.
      j = 0 ifTrue: [j := aString size + 1].
      lines add: (aString copyFrom: i to: j - 1).
      i := j + 1].
    (stamps isNil or: [stamps size > lines size]) ifTrue: [stamps := OrderedCollection new].
    now := nil.
    [stamps size < lines size] whileTrue: [
      now isNil ifTrue: [ | d | d := DateTime now. now := (Time pad: d hour) , ':' , (Time pad: d minute) , ':' , (Time pad: d second)].
      stamps add: now].
    out := WriteStream on: (String new: aString size + (lines size * 9)).
    lines doWithIndex: [:l :k |
      k > 1 ifTrue: [out nl].
      l isEmpty ifFalse: [out nextPutAll: (stamps at: k); space; nextPutAll: l]].
    (aString notEmpty and: [aString last = Character nl]) ifTrue: [out nl].
    ^out contents
  ]
  isStampAt: line [
    ^line size >= 9 and: [(line at: 3) = $: and: [(line at: 6) = $: and: [(line at: 9) = $ ]]]
  ]
  drawStampsOn: c [
    | t |
    left = 0 ifFalse: [^self].
    t := self theme.
    0 to: (c height - 1 min: buffer lineCount - 1 - top) do: [:y | | line |
      line := buffer lineAt: top + y.
      (self isStampAt: line) ifTrue: [
        c text: (line copyFrom: 1 to: 8) x: 0 y: y width: 8 attr: t dim.
        self class levels do: [:w |
          ((line size >= (9 + w size)) and: [(line copyFrom: 10 to: 9 + w size) = w]) ifTrue: [
            c text: w x: 9 y: y width: (Utf8 columnsOf: w) attr: t error]]]]
  ]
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
  | window object stack fields valueView input job inferredIvars mirror slots evalCap |
  Inspector class >> appName [ ^'Inspecteur' ]
  "--- miroirs (plan des applications en vats légers, étape 7) : l'inspecteur lit et écrit l'objet par
   un miroir d'objet (LiveObjectMirror) ; en lecture seule (Inspector readOnly: true, ou placé dans
   un vat sans Inspector readOnly: false), écrire un champ et évaluer sont refusés. Placé dans un
   vat en écriture, ses évaluations passent par une capacité prise dans l'hôte au rattachement."
  ReadOnly := nil.
  Inspector class >> readOnly: aBooleanOrNil [ ReadOnly := aBooleanOrNil ]
  isReadOnly [ ^ReadOnly == true or: [ReadOnly isNil and: [self class isIsolatedHere]] ]
  prepareForVat: rootCapability [
    (evalCap isNil and: [self isReadOnly not]) ifTrue: [evalCap := rootCapability attenuateTo: #(#compile #globals #output)]
  ]
  mirrorOn: anObject [ ^self isReadOnly ifTrue: [LiveObjectMirror readOnlyOn: anObject] ifFalse: [LiveObjectMirror on: anObject] ]
  mirror [ ^mirror ]
  Inspector class >> appDescription [ ^'champs d''un objet, évaluation avec self = l''objet' ]
  Inspector class >> appCategory [ ^'Développement' ]
  Inspector class >> defineActions: a [
    super defineActions: a.
    (a name: #diveField label: 'Inspecter le champ' do: [:i | i fields open]) category: 'Objet'.
    ((a name: #back label: 'Revenir' do: [:i | i back]) category: 'Objet'; yourself)
      enabled: [:i | i window focusView == i fields].
    ((a name: #inferredTypes label: 'Types inférés des variables' do: [:i | i toggleInferredTypes]) category: 'Objet'; yourself)
      enabled: [:i | i window focusView == i fields].
    (a name: #browseClass label: 'Navigateur sur la classe' do: [:i | i browseClass]) category: 'Objet'.
    (a name: #changeField label: 'Changer la valeur du champ…' do: [:i | i changeField]) category: 'Objet'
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
  "champs : self, variables d'instance nommées, éléments indexés (500 au plus) ; empreintes d'une
   classe — lus par le miroir ; slots : pour chaque ligne, #(#field i) ou #(#indexed i) si elle
   s'écrit, nil sinon"
  fieldsOf: o [
    | r names n m s cls |
    r := OrderedCollection new.
    s := OrderedCollection new.
    r add: (Association key: 'self' value: o). s add: nil.
    "tout est lu par le miroir : rien n'est envoyé à l'objet (un mandataire n'est pas déclenché)"
    m := o == object ifTrue: [mirror ifNil: [mirror := self mirrorOn: o]] ifFalse: [self mirrorOn: o].
    cls := m objectClass.
    "mandataire (Proxy, 81-proxy.st) : son gestionnaire et sa cible à la demande (autorité
     d'administration : rien dans un vat)"
    m isProxy ifTrue: [
      m proxyHandler ifNotNil: [:h | | t |
        t := m proxyTarget.
        ((t class inheritsFrom: ProxyCore) and: [t class canUnderstand: #inspectorFields])
          ifTrue: [
            "référence à protocole propre (promesse, référence d'un vat) : son bord et ses champs,
             lus sur son cœur"
            (Edge kindOf: o) == #direct ifFalse: [r add: (Association key: 'bord' value: (Edge describe: o)). s add: nil].
            t inspectorFields do: [:a | r add: a. s add: nil]]
          ifFalse: [
            r add: (Association key: 'gestionnaire' value: h). s add: nil.
            r add: (Association key: 'cible' value: t). s add: nil]].
      o == object ifTrue: [slots := s].
      ^r].
    "mandataire à l'ancienne (promesse, référence lointaine, membrane) : ses propres champs, sans
     rien envoyer à ce qu'il désigne ; nombres (flottant, grand entier) : leurs champs lisibles"
    (cls canUnderstand: #inspectorFields) ifTrue: [
      "bord de la référence (89-vatmembrane.st) : genre et règle"
      (Edge kindOf: o) == #direct ifFalse: [r add: (Association key: 'bord' value: (Edge describe: o)). s add: nil].
      o inspectorFields do: [:a | r add: a. s add: nil].
      o == object ifTrue: [slots := s].
      ^r].
    names := m fieldNames.
    1 to: m fieldCount do: [:i |
      r add: (i <= names size ifTrue: [names at: i] ifFalse: ['slot ', i printString]) -> (m fieldAt: i).
      s add: (Array with: #field with: i)].
    ((self class: cls is: String) or: [self class: cls is: Integer]) ifFalse: [
      n := m indexedSize min: 500.
      1 to: n do: [:i | r add: i printString -> (m indexedAt: i). s add: (Array with: #indexed with: i)]].
    "classe : empreintes de sa forme et de son code (82-classhash.st)"
    (self class: cls is: Behavior) ifTrue: [
      r add: 'shapeHash' -> o shapeHash; add: 'behaviorHash' -> o behaviorHash. s add: nil; add: nil].
    o == object ifTrue: [slots := s].
    ^r
  ]
  "aClass ou une de ses sous-classes (la classe lue par le miroir : rien n'est envoyé à l'objet)"
  class: cls is: aClass [ ^cls == aClass or: [cls inheritsFrom: aClass] ]
  "écrit v dans la ligne k (rang dans les champs) par le miroir ; nil si réussi, sinon le message"
  setField: k to: v [
    | sl |
    sl := (slots notNil and: [k between: 1 and: slots size]) ifTrue: [slots at: k] ifFalse: [nil].
    sl isNil ifTrue: [^'ce champ ne se modifie pas'].
    "champ déclaré (<ivar: #x type: 'T'>) : une valeur hors de son type est refusée (types valeurs 7)"
    sl first == #field ifTrue: [
      (TypedForm errorOf: v field: sl last of: mirror objectClass) ifNotNil: [:msg | ^msg]].
    ^[(sl first == #field) ifTrue: [mirror fieldAt: sl last put: v] ifFalse: [mirror indexedAt: sl last put: v]. nil]
      on: Error do: [:e | ToolEval describe: e]
  ]
  "demande une expression (évaluée avec self = l'objet) et l'écrit dans le champ choisi"
  changeField [
    | k |
    self isReadOnly ifTrue: [^desktop message: 'Inspecteur en lecture seule'].
    k := fields selection.
    (slots isNil or: [k isNil or: [k < 1 or: [k > slots size or: [(slots at: k) isNil]]]]) ifTrue: [^desktop message: 'Ce champ ne se modifie pas'].
    desktop prompt: 'Nouvelle valeur de ' , (fields items at: k) key , ' :' initial: '' then: [:src |
      (job notNil and: [job isRunning]) ifTrue: [^desktop message: 'Évaluation en cours'].
      job := ToolJob run: [self runEvaluation: src] in: desktop then: [:r | | err |
        job := nil.
        (r at: 1)
          ifTrue: [
            err := self setField: k to: (r at: 2).
            self refresh.
            desktop message: (err isNil ifTrue: ['Champ modifié'] ifFalse: ['Refusé : ' , err])]
          ifFalse: [desktop message: 'Erreur : ' , (r at: 2)]]]
  ]
  "évaluation avec self = l'objet (dans le processus du calcul) ; par la capacité prise dans l'hôte
   si l'inspecteur est placé dans un vat"
  runEvaluation: src [
    evalCap notNil ifTrue: [^evalCap grant: [ToolEval evaluate: src for: object]].
    ^ToolEval evaluate: src for: object
  ]
  show: anObject [
    object := anObject.
    mirror := nil.
    inferredIvars := nil.
    fields items: (self fieldsOf: object).
    fields selection: 1.
    self showField: fields selectedItem.
    window title: 'Inspecteur : ', (ToolEval print: object class max: 40) , (self isReadOnly ifTrue: [' (lecture seule)'] ifFalse: ['']).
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
    self isReadOnly ifTrue: [^desktop message: 'Inspecteur en lecture seule : pas d''évaluation'].
    job := ToolJob run: [self runEvaluation: src] in: desktop then: [:r |
      job := nil.
      valueView text: ((r at: 3), ((r at: 1)
        ifTrue: [ToolEval print: (r at: 2)]
        ifFalse: ['Erreur : ', (r at: 2)])).
      (r at: 1) ifTrue: [| i | i := fields selection. fields items: (self fieldsOf: object). fields selection: i]]
  ]
]

"--- liste de méthodes (senders, implementors) avec leur source éditable"
Application subclass: MethodList [
  | window list source notes codeEnv |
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
    "recherches depuis la liste : par l'environnement de ses miroirs (s'il est vivant)"
    (list items notEmpty and: [list items first environment isLive]) ifTrue: [codeEnv := list items first environment].
    list selection: 1.
    window focusView: list.
    ^self
  ]
  codeEnvironment [ ^codeEnv ifNil: [super codeEnvironment] ]
  accept [
    | m err new |
    m := list selectedItem.
    m isNil ifTrue: [^nil].
    err := nil.
    "(environnement en lecture seule : MirrorError)"
    new := [m methodClass compile: source text ifFail: [:e | err := e. nil]] on: MirrorError do: [:e | err := e. nil].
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

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Application Array Association Behavior BrokenPromise Browser Capability Character Compiler DateTime
  Debugger Delay Desktop Dictionary Edge Error EvalEntry EvalHistory EvalText Fs Input Integer Key LineInput ListView
  LiveObjectMirror MirrorError NavList Object OrderedCollection Processor ProxyCore Rect Semaphore ShellSyntax
  ShellSyntaxError ShellTool Smalltalk SplitView StParser String TextView Time Transcript TypedForm UserInterrupt
  Utf8 Vat View WriteStream"
