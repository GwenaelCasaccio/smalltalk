"Outils des vats légers (plan des vats légers, étape 8).

 - VatEnvironment on: unVat : environnement de miroirs sur la vue d'un vat (Browser openIn:on:) :
   les classes qu'il nomme, chacune avec son mode (#share, #module, #private) ; une classe partagée
   y est en lecture seule (la changer = la publier, 88-vatpublish.st), une classe d'un module
   instancié dans le vat se compile contre sa vue et sa table de symboles (méthodes privées au vat).
 - VatReport : la description d'un vat en texte (vue, modes, symboles, modules, extensions).
 - application « Vats légers » (VatTool) : liste des vats légers vivants | description | évaluation
   dans le vat (sa vue) ; n nouveau vat, m module (fichier), b navigateur sur sa vue, i inspecter, d arrêter, g relire, ? aide."
Environment subclass: VatEnvironment [
  | vat |
  VatEnvironment class >> on: aVat [ ^self new setVat: aVat ]
  setVat: aVat [ vat := aVat ]
  vat [ ^vat ]
  name [ ^'vat ' , (vat name ifNil: ['?']) ]
  isLive [ ^false ]
  isComplete [ ^false ]
  bindings [ ^vat view isLinked ifTrue: [vat view bindings] ifFalse: [#()] ]
  "les classes que la vue nomme (côté instance), triées par nom"
  classes [
    | r |
    r := ((self bindings select: [:a | a value isKindOf: Behavior]) collect: [:a | self mirrorOn: a value]) asArray.
    ^r sort: [:a :b | a name <= b name]; yourself
  ]
  classNamed: aString [
    self bindings do: [:a | (a key asString = aString asString and: [a value isKindOf: Behavior]) ifTrue: [^self mirrorOn: a value]].
    ^nil
  ]
  "mode d'une classe dans la vue : #share, #module, #private, ou #absent"
  modeOf: aClass [
    | c |
    c := aClass instanceClass.
    self bindings do: [:a | a value == c ifTrue: [^vat view modeOf: a key]].
    ^#absent
  ]
  isModuleClass: aClass [ ^vat modules anySatisfy: [:m | m includesClass: aClass] ]
  implementorsOf: aSymbol [
    | r |
    r := OrderedCollection new.
    self classes do: [:c | {c reflectee. c reflectee class} do: [:b |
      (b ownMethodAt: aSymbol) ifNotNil: [:m | r add: (self mirrorOnMethod: m)]]].
    ^r asArray
  ]
  sendersOf: aSymbol [
    | r |
    r := OrderedCollection new.
    self classes do: [:c | {c reflectee. c reflectee class} do: [:b |
      b selectors do: [:s | | m | m := b ownMethodAt: s. (m notNil and: [m sendsSelector: aSymbol]) ifTrue: [r add: (self mirrorOnMethod: m)]]]].
    ^r asArray
  ]
  mirrorOn: aBehavior [ ^VatClassMirror on: aBehavior in: self ]
  mirrorOnMethod: aCompiledMethod [ ^LiveMethodMirror on: aCompiledMethod in: self ]
]

LiveClassMirror subclass: VatClassMirror [
  mode [ ^environment modeOf: reflectee ]
  isEditable [ ^environment isModuleClass: reflectee instanceClass ]
  "sous-classes vues par la vue (une classe privée n'a pas de globale)"
  subclasses [ ^environment classes select: [:c | c reflectee superclass == reflectee instanceClass] ]
  compile: aString ifFail: failBlock [
    | r e v |
    self isEditable ifFalse: [
      e := CompileError new line: 0; messageText: self name , ' is shared: read-only in a vat (publish the change)'; yourself.
      ^failBlock numArgs = 0 ifTrue: [failBlock value] ifFalse: [failBlock value: e]].
    v := environment vat.
    r := reflectee primCompile: aString view: v view bindings symbols: v symbols mirror: StructureMirror system.
    (r isKindOf: CompiledMethod) ifTrue: [^environment mirrorOnMethod: r].
    e := CompileError new line: (r at: 1); messageText: (r at: 2); yourself.
    ^failBlock numArgs = 0 ifTrue: [failBlock value] ifFalse: [failBlock value: e]
  ]
  removeSelector: aSymbol [
    self isEditable ifFalse: [^VatError signal: self name , ' is shared: read-only in a vat'].
    ^reflectee primRemoveSelector: aSymbol mirror: StructureMirror system
  ]
]

"description d'un vat en texte"
Object subclass: VatReport [
  VatReport class >> of: aVat [
    | s v names |
    s := WriteStream on: (String new: 512).
    s nextPutAll: 'Vat '; nextPutAll: (aVat name ifNil: ['(sans nom)']);
      nextPutAll: (aVat isLight ifTrue: [' — léger'] ifFalse: [' — hôte']);
      nextPutAll: ', '; print: aVat turnCount; nextPutAll: ' tours';
      nextPutAll: (aVat isDead ifTrue: [', arrêté'] ifFalse: [', en marche']); nl.
    aVat isLight ifFalse: [^s contents].
    v := aVat view.
    s nextPutAll: 'Vue '; nextPutAll: (v isLinked ifTrue: ['liée'] ifFalse: ['non liée']); nl.
    #(#share #private #far #module) do: [:mode |
      names := (self names: v mode: mode) collect: [:n | n asString].
      names isEmpty ifFalse: [
        s nextPutAll: '  '; nextPutAll: mode; nextPutAll: ' ('; print: names size; nextPutAll: ') : '.
        (names asSortedCollection asArray first: (names size min: 12)) do: [:n | s nextPutAll: n] separatedBy: [s space].
        names size > 12 ifTrue: [s nextPutAll: ' …'].
        s nl]].
    aVat symbols isNil ifFalse: [
      s nextPutAll: 'Symboles : '; print: aVat symbols imports size; nextPutAll: ' importés, ';
        print: aVat symbols privates size; nextPutAll: ' privés'; nl].
    aVat modules isEmpty ifFalse: [
      s nextPutAll: 'Modules :'; nl.
      aVat modules do: [:m |
        s nextPutAll: '  '; nextPutAll: m module name; nextPutAll: ' : '.
        m classNames do: [:n | s nextPutAll: n] separatedBy: [s space].
        m extensions isEmpty ifFalse: [
          s nextPutAll: ' ; extensions : '.
          m extensionNames do: [:n | s nextPutAll: n] separatedBy: [s space]].
        s nl]].
    ^s contents
  ]
  "noms de la vue de ce mode (les classes des modules : par les liaisons)"
  VatReport class >> names: aView mode: aMode [
    aMode == #module ifTrue: [
      aView isLinked ifFalse: [^#()].
      ^(aView bindings select: [:a | (aView modeOf: a key) == #module]) collect: [:a | a key]].
    ^aView names select: [:n | (aView modeOf: n) == aMode]
  ]
]

View subclass: VatToolStatus [
  | tool |
  tool: aTool [ tool := aTool ]
  canFocus [ ^false ]
  drawOn: c [
    | t |
    t := self theme.
    c fill: c bounds attr: t status.
    c text: ' ' , tool statusText x: 0 y: 0 width: c width attr: t status
  ]
]

Application subclass: VatTool [
  | window list info output input status job |
  VatTool class >> appName [ ^'Vats légers' ]
  VatTool class >> appDescription [ ^'vats d''une même VM : vue, symboles, modules, évaluation, navigateur' ]
  VatTool class >> appCategory [ ^'Conteneurs' ]
  VatTool class >> isSingleInstance [ ^true ]
  VatTool class >> defineActions: a [
    | act onList |
    super defineActions: a.
    onList := [:t | t window focusView == t list].
    act := [:n :l :blk | ((a name: n label: l do: blk) category: 'Vat'; yourself) enabled: onList; yourself].
    act value: #create value: 'Nouveau vat léger…' value: [:t | t create].
    act value: #loadModule value: 'Instancier un module (fichier)…' value: [:t | t loadModule].
    ((a name: #evaluate label: 'Évaluer dans le vat' do: [:t | t window focusView: t input]) category: 'Vat'; yourself) shortcutText: 'Entrée'.
    act value: #browse value: 'Navigateur sur sa vue' value: [:t | t browse].
    act value: #inspectVat value: 'Inspecter le vat' value: [:t | t inspectVat].
    act value: #processes value: 'Processus du vat' value: [:t | t processes].
    act value: #stopVat value: 'Arrêter le vat…' value: [:t | t stopVat].
    act value: #refresh value: 'Relire' value: [:t | t refresh].
    act value: #help value: 'Aide' value: [:t | t help]
  ]
  VatTool class >> defineKeys: k [
    super defineKeys: k.
    #(#('n' #create) #('m' #loadModule) #('b' #browse) #('i' #inspectVat) #('p' #processes) #('d' #stopVat) #('g' #refresh) #('?' #help)) do: [:p | k bind: (p at: 1) to: (p at: 2)]
  ]
  "les vats légers vivants (après une collecte)"
  VatTool class >> lightVats [ ^(Vat allInstances select: [:v | v isLight and: [v isDead not]]) asArray ]
  VatTool class >> openIn: aDesktop [ ^(self launchIn: aDesktop) ]
  start [ self openIn: desktop ]
  openIn: aDesktop [
    | right |
    self attachTo: aDesktop.
    list := ListView new.
    list displayBlock: [:v | (v name ifNil: ['(sans nom)']) , '  (' , v turnCount printString , ' tours)'].
    list onSelect: [:v | self showVat].
    list onOpen: [:v | window focusView: input].
    info := TextView new.
    info readOnly: true.
    output := TextView new.
    output readOnly: true.
    input := LineInput new.
    input onAccept: [:src | self evaluate: src].
    status := VatToolStatus new tool: self.
    right := (SplitView vertical: {info. output. input}) weights: #(-3 1 -1); yourself.
    window := self
      open: ((SplitView vertical: {(SplitView horizontal: {list. right}) weights: #(1 3); yourself. status}) weights: #(1 -1); yourself)
      title: 'Vats légers'.
    window menuBlock: [self contextMenuEntries].
    window focusView: list.
    self refresh.
    ^self
  ]
  window [ ^window ]
  list [ ^list ]
  info [ ^info ]
  output [ ^output ]
  input [ ^input ]
  vat [ ^list selectedItem ]
  activated [ super activated. list isNil ifFalse: [self refresh] ]
  refresh [
    | v |
    v := self vat.
    list items: VatTool lightVats.
    (v notNil and: [list items includes: v])
      ifTrue: [list selectItem: v]
      ifFalse: [list items isEmpty ifFalse: [list selection: 1]].
    self showVat
  ]
  showVat [
    | v |
    list computeLabels.
    v := self vat.
    info text: (v isNil ifTrue: ['Aucun vat léger : n pour en créer un'] ifFalse: [VatReport of: v]).
    desktop invalidate
  ]
  statusText [
    ^(self isRunning ifTrue: ['⟳ évaluation · '] ifFalse: ['']) , list items size printString ,
      ' vat(s) · n nouveau · m module · Entrée évaluer · b navigateur · i inspecter · p processus · d arrêter · ? aide'
  ]
  "--- création : un nom, des globales à partager et des sélecteurs à importer en plus de la vue
   standard"
  create [
    desktop prompt: 'Nom du vat :' initial: '' then: [:n |
      desktop prompt: 'Partager aussi (noms de globales, vide = vue standard) :' initial: '' then: [:names |
        desktop prompt: 'Importer aussi (sélecteurs, vide = ceux de la vue standard) :' initial: '' then: [:sels |
          self create: n sharing: names allowing: sels]]]
  ]
  create: aName sharing: aString [ ^self create: aName sharing: aString allowing: '' ]
  "rend le vat, ou nil (message dans la barre d'état) ; noms séparés par des blancs ou des virgules"
  create: aName sharing: aString allowing: selString [
    | n view names sels v |
    n := aName trimSeparators.
    n isEmpty ifTrue: [desktop message: 'Nom vide'. ^nil].
    names := (aString copyReplacing: $, with: $ ) substrings.
    names do: [:x | (Smalltalk includesKey: x asSymbol) ifFalse: [desktop message: 'Pas une globale : ' , x. ^nil]].
    sels := (selString copyReplacing: $, with: $ ) substrings.
    sels do: [:x | (VatTool isSelectorText: x) ifFalse: [desktop message: 'Pas un sélecteur : ' , x. ^nil]].
    view := VatView standard.
    names do: [:x | view share: x asSymbol].
    sels do: [:x | view allow: x asSymbol].
    v := [Vat light: n view: view] on: Error do: [:e | desktop message: 'Erreur : ' , e messageText. ^nil].
    self refresh.
    list selectItem: v.
    self showVat.
    desktop message: 'Vat créé : ' , n.
    ^v
  ]
  "unaire (lettres, chiffres, _), binaire (caractères d'opérateur) ou à mots-clés (a:b:)"
  VatTool class >> isSelectorText: s [
    s isEmpty ifTrue: [^false].
    (s allSatisfy: [:c | '+-*/\\<>=~@%&?!,|' includes: c]) ifTrue: [^true].
    s first isLetter ifFalse: [^false].
    (s allSatisfy: [:c | c isLetter or: [c isDigit or: [c = $_ or: [c = $:]]]]) ifFalse: [^false].
    ^(s includes: $:) not or: [s last = $: and: [(s indexOfSubstring: '::') = 0]]
  ]

  "--- modules : un fichier de classes (syntaxe GNU) instancié dans le vat ; un module du même nom
   déjà instancié est rechargé (migration des instances)"
  loadModule [
    self needVat ifFalse: [^nil].
    desktop chooseFile: 'Module à instancier' in: nil filter: '*.st' then: [:p | self loadModule: p]
  ]
  loadModule: aPath [
    | src name m old v |
    self needVat ifFalse: [^nil].
    v := self vat.
    src := [Fs read: aPath] on: Error do: [:e | desktop message: 'Lecture impossible : ' , e messageText. ^nil].
    name := Fs basename: aPath.
    (name endsWith: '.st') ifTrue: [name := name copyFrom: 1 to: name size - 3].
    m := VatModule named: name source: src.
    old := v modules detect: [:i | i module name = name] ifNone: [nil].
    [old isNil ifTrue: [v instantiate: m] ifFalse: [old reload: m]]
      on: Error do: [:e | desktop message: 'Module refusé : ' , e messageText. ^nil].
    self showVat.
    desktop message: (old isNil ifTrue: ['Module instancié : '] ifFalse: ['Module rechargé : ']) , name.
    ^m
  ]
  "un calcul fini tout de suite appelle son bloc avant que job ne soit posé : tester s'il tourne"
  isRunning [ | j | j := job. ^j notNil and: [j isRunning] ]
  needVat [
    self vat isNil ifTrue: [desktop message: 'Choisir un vat'. ^false].
    ^true
  ]
  "le texte compilé contre la vue du vat, évalué dans un de ses tours"
  evaluate: src [
    | v |
    self needVat ifFalse: [^nil].
    self isRunning ifTrue: [^desktop message: 'Évaluation en cours'].
    v := self vat.
    job := ToolJob run: [VatTool result: [(v evaluate: src) wait]] in: desktop then: [:r |
      job := nil.
      output appendLine: '> ' , src.
      output appendLine: r.
      output row: (output lines size - 1 max: 0) col: 0.
      self showVat]
  ]
  VatTool class >> result: aBlock [
    ^[ToolEval print: aBlock value max: 2000] on: Error do: [:e |
      'Erreur : ' , e class name , ' : ' , (e messageText ifNil: [''])]
  ]
  browse [
    self needVat ifFalse: [^nil].
    Browser openIn: desktop on: (VatEnvironment on: self vat)
  ]
  inspectVat [ self needVat ifTrue: [Inspector inspect: self vat in: desktop] ]
  processes [ self needVat ifTrue: [VatProcessTool openIn: desktop on: self vat] ]
  stopVat [
    | v |
    self needVat ifFalse: [^nil].
    v := self vat.
    desktop confirm: 'Arrêter le vat ' , (v name ifNil: ['?']) , ' ?' then: [:ok |
      ok ifTrue: [v stop. self refresh. desktop message: 'Vat arrêté']]
  ]
  help [
    ResultViewer open: 'Vats légers : un vat par ligne (vivants, d''après le tas).
n : nouveau vat léger (son nom, les globales à partager et les sélecteurs à importer en plus de VatView standard)
m : instancier un module (fichier .st de classes ; un module du même nom est rechargé)
Entrée : évaluer dans le vat (texte compilé contre sa vue, dans un de ses tours)
b : navigateur sur sa vue (classes partagées en lecture seule, classes de ses modules modifiables)
i : inspecter le vat · p : ses processus (cadres, variables, suspendre, terminer…) · d : l''arrêter · g : relire' title: 'Aide : Vats légers' in: desktop
  ]
]

"application « Processus d'un vat » : les processus d'un vat léger par leurs miroirs (88-vatprocess.st),
 ouverte par l'outil des vats (p) ; placée dans son propre vat, elle ne tient que les ProcessMirror
 bornés au vat visé (ses opérations servies par la capacité #processes de ce vat) : processus |
 cadres du processus choisi (suspendu ou en attente) | source du cadre (ligne courante marquée) |
 variables ; s suspendre, r reprendre, t terminer, i interrompre, g relire"
Application subclass: VatProcessTool [
  | window procs frames source vars vatName mirrorSource |
  VatProcessTool class >> appName [ ^'Processus d''un vat' ]
  VatProcessTool class >> appDescription [ ^'processus d''un vat léger : cadres, variables, suspendre, terminer' ]
  VatProcessTool class >> appCategory [ ^'Conteneurs' ]
  VatProcessTool class >> defaultPlacement [ ^#vat ]
  VatProcessTool class >> defineActions: a [
    | act |
    super defineActions: a.
    act := [:n :l :blk | (a name: n label: l do: blk) category: 'Processus'].
    act value: #suspendProcess value: 'Suspendre' value: [:t | t suspendProcess].
    act value: #resumeProcess value: 'Reprendre' value: [:t | t resumeProcess].
    act value: #terminateProcess value: 'Terminer…' value: [:t | t terminateProcess].
    act value: #interruptProcess value: 'Interrompre (Ctrl-C dans le processus)' value: [:t | t interruptProcess].
    act value: #refresh value: 'Relire' value: [:t | t refresh]
  ]
  VatProcessTool class >> defineKeys: k [
    super defineKeys: k.
    #(#('s' #suspendProcess) #('r' #resumeProcess) #('t' #terminateProcess) #('i' #interruptProcess) #('g' #refresh)) do: [:p | k bind: (p at: 1) to: (p at: 2)]
  ]
  "depuis l'hôte : l'outil reçoit un bloc qui rend les miroirs bornés du vat (rien d'autre du vat)"
  VatProcessTool class >> openIn: aDesktop on: aVat [
    | name src |
    Processor activeProcess vat isNil ifFalse: [^VatError signal: 'the processes of a vat are given by the host'].
    aVat processCapability.
    name := aVat name ifNil: ['?'].
    src := [aVat processMirrors].
    ^self runNew: [:app | app openIn: aDesktop vatName: name mirrors: src] in: aDesktop
  ]
  start [ ^self ]
  window [ ^window ]
  processList [ ^procs ]
  frameList [ ^frames ]
  source [ ^source ]
  variableList [ ^vars ]
  openIn: aDesktop vatName: aName mirrors: aBlock [
    | left right |
    vatName := aName.
    mirrorSource := aBlock.
    procs := ListView new.
    procs displayBlock: [:m | (m name ifNil: ['(sans nom)']) , '  ' , m status printString].
    procs onSelect: [:m | self showFrames].
    frames := ListView new.
    frames displayBlock: [:f | f label].
    frames onSelect: [:f | self showFrame].
    source := TextView new.
    source readOnly: true.
    source highlight: true.
    vars := ListView new.
    vars displayBlock: [:a | a key , ' = ' , (VatProcessTool print: a value)].
    left := (SplitView vertical: {procs. frames}) weights: #(1 2); yourself.
    right := (SplitView vertical: {source. vars}) weights: #(2 1); yourself.
    window := self open: ((SplitView horizontal: {left. right}) weights: #(1 2); yourself) title: 'Processus du vat ' , aName.
    window menuBlock: [self contextMenuEntries].
    window focusView: procs.
    self refresh.
    ^self
  ]
  VatProcessTool class >> print: anObject [
    ^[| s | s := anObject printString. s size > 200 ifTrue: [(s copyFrom: 1 to: 200) , '…'] ifFalse: [s]]
      on: Error do: [:e | '(illisible : ' , e messageText , ')']
  ]
  mirrors [ ^mirrorSource value ]
  process [ ^procs selectedItem ]
  refresh [
    | p ms |
    p := self process.
    ms := [self mirrors] on: Error do: [:e | desktop message: 'Erreur : ' , e messageText. #()].
    procs items: ms.
    "(un miroir neuf à chaque lecture : le même processus se retrouve par son nom)"
    ms isEmpty ifFalse: [| i |
      i := p isNil ifTrue: [0] ifFalse: [ms indexOf: (ms detect: [:m | m name = p name] ifNone: [nil])].
      procs selection: (i = 0 ifTrue: [1] ifFalse: [i])].
    self showFrames
  ]
  showFrames [
    | p |
    p := self process.
    frames items: (p isNil ifTrue: [#()] ifFalse: [p framesUpTo: 50]).
    frames items isEmpty ifFalse: [frames selection: 1].
    self showFrame
  ]
  showFrame [
    | f |
    f := frames selectedItem.
    f isNil ifTrue: [source text: ''. vars items: #(). ^self].
    source text: ([f sourceString] on: Error do: [:e | '']).
    ([f currentLine] on: Error do: [:e | nil]) ifNotNil: [:l | source row: (l - 1 max: 0) col: 0].
    vars items: ([f variables asArray] on: Error do: [:e | #()]).
    desktop invalidate
  ]
  "une opération sur le processus choisi, par son miroir ; puis relire"
  apply: aSymbol label: aString [
    | p |
    p := self process.
    p isNil ifTrue: [^desktop message: 'Choisir un processus'].
    [p perform: aSymbol] on: Error do: [:e | ^desktop message: 'Refusé : ' , e messageText].
    Processor yield.
    self refresh.
    desktop message: aString , ' : ' , (p name ifNil: ['(sans nom)'])
  ]
  suspendProcess [ self apply: #suspend label: 'Suspendu' ]
  resumeProcess [ self apply: #resume label: 'Repris' ]
  interruptProcess [ self apply: #interrupt label: 'Interrompu' ]
  terminateProcess [
    self process isNil ifTrue: [^desktop message: 'Choisir un processus'].
    desktop confirm: 'Terminer ' , (self process name ifNil: ['(sans nom)']) , ' ?' then: [:ok |
      ok ifTrue: [self apply: #terminate label: 'Terminé']]
  ]
]

Eval [ Application register: VatTool. Application register: GrantsTool ]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Application Array Behavior Browser CompileError CompiledMethod Environment Error Fs GrantsTool
  Inspector LineInput ListView LiveClassMirror LiveMethodMirror Object OrderedCollection Processor
  ResultViewer Smalltalk SplitView String StructureMirror TextView ToolEval ToolJob Vat VatError VatModule
  VatView View WriteStream"
