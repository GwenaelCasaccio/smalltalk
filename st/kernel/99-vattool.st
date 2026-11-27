"Outils des vats légers (plan des vats légers, étape 8).

 - VatEnvironment on: unVat : environnement de miroirs sur la vue d'un vat (Browser openIn:on:) :
   les classes qu'il nomme, chacune avec son mode (#share, #module, #private) ; une classe partagée
   y est en lecture seule (la changer = la publier, 88-vatpublish.st), une classe d'un module
   instancié dans le vat se compile contre sa vue et sa table de symboles (méthodes privées au vat).
 - VatReport : la description d'un vat en texte (vue, modes, symboles, modules, extensions).
 - application « Vats légers » (VatTool) : liste des vats légers vivants | description | évaluation
   dans le vat (sa vue) ; n nouveau vat, b navigateur sur sa vue, i inspecter, d arrêter, g relire, ? aide."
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
    ((a name: #evaluate label: 'Évaluer dans le vat' do: [:t | t window focusView: t input]) category: 'Vat'; yourself) shortcutText: 'Entrée'.
    act value: #browse value: 'Navigateur sur sa vue' value: [:t | t browse].
    act value: #inspectVat value: 'Inspecter le vat' value: [:t | t inspectVat].
    act value: #stopVat value: 'Arrêter le vat…' value: [:t | t stopVat].
    act value: #refresh value: 'Relire' value: [:t | t refresh].
    act value: #help value: 'Aide' value: [:t | t help]
  ]
  VatTool class >> defineKeys: k [
    super defineKeys: k.
    #(#('n' #create) #('b' #browse) #('i' #inspectVat) #('d' #stopVat) #('g' #refresh) #('?' #help)) do: [:p | k bind: (p at: 1) to: (p at: 2)]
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
      ' vat(s) · n nouveau · Entrée évaluer · b navigateur · i inspecter · d arrêter · ? aide'
  ]
  "--- création : un nom, puis des globales à partager en plus de la vue standard"
  create [
    desktop prompt: 'Nom du vat :' initial: '' then: [:n |
      desktop prompt: 'Partager aussi (noms de globales, vide = vue standard) :' initial: '' then: [:names |
        self create: n sharing: names]]
  ]
  "rend le vat, ou nil (message dans la barre d'état)"
  create: aName sharing: aString [
    | n view names v |
    n := aName trimSeparators.
    n isEmpty ifTrue: [desktop message: 'Nom vide'. ^nil].
    names := (aString copyReplacing: $, with: $ ) substrings.
    names do: [:x | (Smalltalk includesKey: x asSymbol) ifFalse: [desktop message: 'Pas une globale : ' , x. ^nil]].
    view := VatView standard.
    names do: [:x | view share: x asSymbol].
    v := [Vat light: n view: view] on: Error do: [:e | desktop message: 'Erreur : ' , e messageText. ^nil].
    self refresh.
    list selectItem: v.
    self showVat.
    desktop message: 'Vat créé : ' , n.
    ^v
  ]
  "un calcul fini tout de suite appelle son bloc avant que job ne soit posé : tester s'il tourne"
  isRunning [ ^job notNil and: [job isRunning] ]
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
  stopVat [
    | v |
    self needVat ifFalse: [^nil].
    v := self vat.
    desktop confirm: 'Arrêter le vat ' , (v name ifNil: ['?']) , ' ?' then: [:ok |
      ok ifTrue: [v stop. self refresh. desktop message: 'Vat arrêté']]
  ]
  help [
    ResultViewer open: 'Vats légers : un vat par ligne (vivants, d''après le tas).
n : nouveau vat léger (son nom, puis les globales à partager en plus de VatView standard)
Entrée : évaluer dans le vat (texte compilé contre sa vue, dans un de ses tours)
b : navigateur sur sa vue (classes partagées en lecture seule, classes de ses modules modifiables)
i : inspecter le vat · d : l''arrêter · g : relire' title: 'Aide : Vats légers' in: desktop
  ]
]

Eval [ Application register: VatTool ]
