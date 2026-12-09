"Outil « Domaines » (plan des domaines, étape 8) : tous les domaines vivants sous un même protocole,
 par préréglage — l'hôte, les modules liés, les vats légers, les VM enfants. Liste | description
 (préréglage, réglages, état, rapport, ce que le domaine sait faire, unités ou modules) | évaluation
 dans le domaine (s'il évalue du texte). Les outils propres à chaque sorte restent : o ouvre celui du
 domaine choisi (Vats légers, Conteneurs, Navigateur)."
Application subclass: DomainTool [
  | window list info output input job |
  DomainTool class >> appName [ ^'Domaines' ]
  DomainTool class >> appDescription [ ^'hôte, modules, vats légers, VM enfants : un seul protocole' ]
  DomainTool class >> appCategory [ ^'Conteneurs' ]
  DomainTool class >> isSingleInstance [ ^true ]
  DomainTool class >> defineActions: a [
    | act onList |
    super defineActions: a.
    onList := [:t | t window focusView == t list].
    act := [:n :l :blk | ((a name: n label: l do: blk) category: 'Domaine'; yourself) enabled: onList; yourself].
    ((a name: #evaluate label: 'Évaluer dans le domaine' do: [:t | t window focusView: t input]) category: 'Domaine'; yourself) shortcutText: 'Entrée'.
    act value: #openSpecific value: 'Outil de cette sorte de domaine' value: [:t | t openSpecific].
    act value: #inspectDomain value: 'Inspecter le domaine' value: [:t | t inspectDomain].
    act value: #stopDomain value: 'Arrêter le domaine…' value: [:t | t stopDomain].
    act value: #refresh value: 'Relire' value: [:t | t refresh].
    act value: #help value: 'Aide' value: [:t | t help]
  ]
  DomainTool class >> defineKeys: k [
    super defineKeys: k.
    #(#('o' #openSpecific) #('i' #inspectDomain) #('d' #stopDomain) #('g' #refresh) #('?' #help)) do: [:p | k bind: (p at: 1) to: (p at: 2)]
  ]
  DomainTool class >> openIn: aDesktop [ ^self launchIn: aDesktop ]
  "une ligne de la liste"
  DomainTool class >> label: aDomain [
    ^aDomain preset , '  ' , (aDomain name ifNil: ['(sans nom)']) , '  ' , aDomain state
  ]
  "description d'un domaine en texte"
  DomainTool class >> describe: aDomain [
    | s r keys |
    s := WriteStream on: String new.
    s nextPutAll: 'Domaine '; nextPutAll: (aDomain name ifNil: ['(sans nom)']); nextPutAll: ' : préréglage ';
      nextPutAll: aDomain preset; nl.
    s nextPutAll: 'Réglages :'.
    DomainSpec settingNames do: [:k | s space; nextPutAll: k; nextPutAll: ' '; nextPutAll: (aDomain spec at: k)].
    s nl.
    aDomain limits isEmpty ifFalse: [
      s nextPutAll: 'Limites :'.
      (aDomain limits keys asSortedCollection: [:a :b | a <= b]) do: [:k |
        s space; nextPutAll: k; nextPutAll: '='; print: (aDomain limits at: k)].
      s nl].
    s nextPutAll: 'État : '; nextPutAll: aDomain state.
    (aDomain stopReason ifNotNil: [:x | s nextPutAll: ' ('; nextPutAll: x asString; nextPut: $)]).
    s nl.
    s nextPutAll: 'Sait faire :'.
    #(#evaluate #blocks #offer #symbols #suspend #priority #stop #unlink) do: [:k |
      (aDomain supports: k) ifTrue: [s space; nextPutAll: k]].
    s nl.
    r := aDomain report.
    keys := (r keys reject: [:k | #(#name #preset #state #units) includes: k]) asSortedCollection: [:a :b | a <= b].
    keys isEmpty ifFalse: [
      s nextPutAll: 'Rapport :'.
      keys do: [:k | s space; nextPutAll: k; nextPutAll: '='; print: (r at: k)].
      s nl].
    aDomain preset == #module ifTrue: [
      s nextPutAll: 'Unités :'; nl.
      aDomain units do: [:u |
        s nextPutAll: '  '; nextPutAll: u unit name; nextPutAll: ' : '.
        u classNames do: [:n | s nextPutAll: (ClassRegistry persistentNameOf: (u classNamed: n))] separatedBy: [s space].
        s nl]].
    (aDomain vat notNil and: [aDomain vat isLight and: [aDomain vat modules notEmpty]]) ifTrue: [
      s nextPutAll: 'Modules :'.
      aDomain vat modules do: [:m | s space; nextPutAll: m module name].
      s nl].
    ^s contents
  ]
  start [ self openIn: desktop ]
  openIn: aDesktop [
    | right |
    self attachTo: aDesktop.
    list := ListView new.
    list displayBlock: [:d | DomainTool label: d].
    list onSelect: [:d | self showDomain].
    list onOpen: [:d | window focusView: input].
    info := TextView new.
    info readOnly: true.
    output := TextView new.
    output readOnly: true.
    input := LineInput new.
    input onAccept: [:src | self evaluate: src].
    right := (SplitView vertical: {info. output. input}) weights: #(-3 1 -1); yourself.
    window := self open: ((SplitView horizontal: {list. right}) weights: #(1 3); yourself) title: 'Domaines'.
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
  domain [ ^list selectedItem ]
  activated [ super activated. list isNil ifFalse: [self refresh] ]
  refresh [
    | d |
    d := self domain.
    list items: Domain all.
    (d notNil and: [list items includes: d])
      ifTrue: [list selectItem: (list items detect: [:x | x = d])]
      ifFalse: [list items isEmpty ifFalse: [list selection: 1]].
    self showDomain
  ]
  showDomain [
    | d |
    list computeLabels.
    d := self domain.
    info text: (d isNil ifTrue: [''] ifFalse: [[DomainTool describe: d] on: Error do: [:e | 'Erreur : ' , e messageText]]).
    desktop invalidate
  ]
  isRunning [ | j | j := job. ^j notNil and: [j isRunning] ]
  "le texte évalué dans le domaine (une promesse attendue par un calcul)"
  evaluate: src [
    | d |
    d := self domain.
    d isNil ifTrue: [^desktop message: 'Choisir un domaine'].
    (d supports: #evaluate) ifFalse: [^desktop message: 'Ce domaine n''évalue pas de texte (' , d preset , ')'].
    self isRunning ifTrue: [^desktop message: 'Évaluation en cours'].
    job := ToolJob run: [DomainTool result: [(d evaluate: src) wait]] in: desktop then: [:r |
      job := nil.
      output appendLine: '> ' , src.
      output appendLine: r.
      output row: (output lines size - 1 max: 0) col: 0.
      self showDomain]
  ]
  DomainTool class >> result: aBlock [
    ^[ToolEval print: aBlock value max: 2000] on: Error do: [:e |
      'Erreur : ' , e class name , ' : ' , (e messageText ifNil: [''])]
  ]
  "l'outil propre à la sorte du domaine choisi"
  openSpecific [
    | d |
    d := self domain.
    d isNil ifTrue: [^desktop message: 'Choisir un domaine'].
    d preset == #lightVat ifTrue: [^VatTool openIn: desktop].
    (d preset == #vat or: [d preset == #container]) ifTrue: [^WorldTool openIn: desktop].
    ^Browser openIn: desktop
  ]
  inspectDomain [ self domain isNil ifFalse: [Inspector inspect: self domain in: desktop] ]
  stopDomain [
    | d |
    d := self domain.
    d isNil ifTrue: [^desktop message: 'Choisir un domaine'].
    (d supports: #stop) ifFalse: [^desktop message: 'Ce domaine ne s''arrête pas (' , d preset , ')'].
    desktop confirm: 'Arrêter le domaine ' , (d name ifNil: ['?']) , ' ?' then: [:ok |
      ok ifTrue: [d stop. self refresh. desktop message: 'Domaine arrêté']]
  ]
  help [
    ResultViewer open: 'Domaines : un par ligne (hôte, modules liés, vats légers, VM enfants), avec leur préréglage et leur état.
Entrée : évaluer dans le domaine (s''il évalue du texte : vat léger, vat, conteneur)
o : l''outil de cette sorte de domaine (Vats légers, Conteneurs, Navigateur)
i : inspecter le domaine · d : l''arrêter · g : relire' title: 'Aide : Domaines' in: desktop
  ]
]

Eval [ Application register: DomainTool ]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Application Array Browser ClassRegistry Domain DomainSpec Error Inspector LineInput ListView
  ResultViewer SplitView String TextView ToolEval ToolJob VatTool WorldTool WriteStream"
