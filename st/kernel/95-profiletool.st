"Profileur dans les outils : commande des shells `profile`, ouverture de KCachegrind / qcachegrind,
 « Profile it » du Workspace (94-tools.st), visionneuse du bureau (ProfileViewer)."

Profiler class extend [
  "programme de visualisation : Profiler viewer: 'chemin', sinon ST_KCACHEGRIND, sinon kcachegrind
   ou qcachegrind du PATH ; nil s'il n'y en a pas"
  viewer [
    | v |
    v := Smalltalk at: #ProfileViewerProgram ifAbsent: [nil].
    v isNil ifFalse: [^v].
    v := Fs getenv: 'ST_KCACHEGRIND'.
    (v notNil and: [v notEmpty]) ifTrue: [^v].
    ^#('kcachegrind' 'qcachegrind') detect: [:p | (Run new which: p) notNil] ifNone: [nil]
  ]
  viewer: aStringOrNil [ Smalltalk at: #ProfileViewerProgram put: aStringOrNil ]
  "ouvre un fichier callgrind dans KCachegrind (détaché) ; rend le chemin absolu"
  openViewerOn: aPath [
    | p v j |
    p := Fs absolute: aPath.
    (Fs exists: p) ifFalse: [^FileError code: 2 path: p].
    v := self viewer.
    v isNil ifTrue: [^RunError signal: 'profile: no KCachegrind (kcachegrind, qcachegrind) ; set ST_KCACHEGRIND or Profiler viewer:'].
    Fs hasGraphicalSession ifFalse: [^RunError signal: 'profile: no graphical session (DISPLAY, WAYLAND_DISPLAY) ; try callgrind_annotate ' , p].
    j := Job launch: (Array with: v with: p) options: 'merge'.
    j closeInput.
    [j wait. j forget] forkAt: Processor userBackgroundPriority.
    ^p
  ]
]

ProfileResult extend [
  shellString [ ^self reportString ]
  "écrit le profil (callgrind, sources) dans aPath et l'ouvre dans KCachegrind"
  openViewerAt: aPath [ self writeCallgrind: aPath. ^Profiler openViewerOn: aPath ]
]

"profile run: [ … ] : rapport ; to: 'x.callgrind' : fichier callgrind et sources ; open: : KCachegrind"
Command subclass: ProfileCommand [
  | last |
  helpText [ ^'profile run: [ ... ]                 profile the block (report ; the result is kept : profile last)
  profile run: [ ... ] to: ''p.callgrind''  also write it in callgrind format (+ p.callgrind.sources/)
  profile run: [ ... ] period: n         sampling period in VM instructions (default 10000)
  profile write: ''p.callgrind''           write the last profile
  profile open: ''p.callgrind''            open a callgrind file in KCachegrind (qcachegrind, ST_KCACHEGRIND)
  profile view                         open the last profile in KCachegrind (written to /tmp)
  profile show                         open the last profile in the desktop (window « Profil »)
  profile last                         the last ProfileResult (value, roots, data, reportString)' ]
  value [ ^last isNil ifTrue: [self help] ifFalse: [last] ]
  run: aBlock [ ^last := Profiler spyOn: aBlock ]
  run: aBlock period: n [ ^last := Profiler spyOn: aBlock period: n ]
  run: aBlock to: aPath [ last := Profiler spyOn: aBlock. last writeCallgrind: aPath. ^last ]
  last [ ^last ]
  write: aPath [ last isNil ifTrue: [^RunError signal: 'profile: no profile yet']. ^last writeCallgrind: aPath ]
  open: aPath [ ^Profiler openViewerOn: aPath ]
  view [
    last isNil ifTrue: [^RunError signal: 'profile: no profile yet'].
    ^last openViewerAt: '/tmp/st-profile.callgrind'
  ]
  printOn: aStream [ aStream nextPutAll: 'profile' ]
]

Eval [ Smalltalk at: 'profile' put: ProfileCommand new ]

"Fenêtre « Profil » : à gauche les fonctions (coût propre, cumulé, appels) ou l'arbre d'appels (t),
 à droite la source de la fonction choisie annotée ligne par ligne (coût propre + coût des appels de
 la ligne) et ses appelés (Entrée : aller à l'appelé). Touches : t arbre/fonctions, s tri (propre /
 cumulé), w écrire en callgrind, k KCachegrind, ? aide."
Application subclass: ProfileViewer [
  | window result data list source callees mode sortBy shown |
  ProfileViewer class >> appName [ ^'Profil' ]
  ProfileViewer class >> appDescription [ ^'profil d''un calcul : fonctions, arbre d''appels, sources annotées' ]
  ProfileViewer class >> appCategory [ ^'Développement' ]
  ProfileViewer class >> defineActions: a [
    | act |
    super defineActions: a.
    act := [:n :l :blk | (a name: n label: l do: blk) category: 'Profil'; yourself].
    act value: #toggleMode value: 'Arbre / fonctions' value: [:v | v toggleMode].
    act value: #toggleSort value: 'Trier par coût propre / cumulé' value: [:v | v toggleSort].
    act value: #promptWrite value: 'Écrire en callgrind…' value: [:v | v promptWrite].
    act value: #openViewer value: 'Ouvrir dans KCachegrind' value: [:v | v openViewer].
    (a name: #help label: 'Aide' do: [:v | v showHelp]) category: 'Aide'
  ]
  ProfileViewer class >> defineKeys: k [
    super defineKeys: k.
    #(#('t' #toggleMode) #('s' #toggleSort) #('w' #promptWrite) #('k' #openViewer) #('?' #help))
      do: [:p | k bind: (p at: 1) to: (p at: 2)]
  ]
  ProfileViewer class >> openIn: aDesktop on: aResult [ ^self runNew: [:app | app openIn: aDesktop on: aResult] in: aDesktop ]
  openIn: aDesktop on: aResult [
    | right split |
    self attachTo: aDesktop. result := aResult. data := aResult data.
    mode := #functions. sortBy := #self.
    list := ListView new.
    list onSelect: [:item | self show: (self functionOfItem: item)].
    list onOpen: [:item | self show: (self functionOfItem: item)].
    source := TextView new.
    source readOnly: true.
    callees := ListView new.
    callees onOpen: [:c | self goTo: c callee].
    right := SplitView vertical: (Array with: source with: callees).
    right weights: #(3 1).
    split := SplitView horizontal: (Array with: list with: right).
    split weights: #(2 3).
    window := self open: split title: self title.
    window menuBlock: [self contextMenuEntries].
    self refresh.
    window focusView: list.
    ^self
  ]
  title [ ^'Profil (' , result samples printString , ' échantillons, ' , result total printString , ' instructions)' ]
  window [ ^window ]
  list [ ^list ]
  source [ ^source ]
  callees [ ^callees ]
  mode [ ^mode ]
  shown [ ^shown ]
  total [ ^data totals first max: 1 ]
  percent: v [ ^result percent: v ]
  pad: s to: n [ ^result pad: s to: n ]
  "--- liste de gauche"
  functionRows [
    | fs |
    fs := data functions asArray.
    sortBy = #self
      ifTrue: [fs sort: [:a :b | (a selfTotal at: 1) >= (b selfTotal at: 1)]]
      ifFalse: [fs sort: [:a :b | (a inclusiveTotal at: 1) >= (b inclusiveTotal at: 1)]].
    ^fs
  ]
  treeRows [
    | rows |
    rows := OrderedCollection new.
    result roots do: [:r | self addTree: r depth: 0 to: rows].
    ^rows
  ]
  addTree: node depth: d to: rows [
    | t |
    t := (node total: 1) at: 1.
    (t * 1000 // (result total max: 1)) < 5 ifTrue: [^self].
    rows add: {node. d. t}.
    (node children asArray sort: [:a :b | ((a total: 1) at: 1) >= ((b total: 1) at: 1)]; yourself)
      do: [:c | self addTree: c depth: d + 1 to: rows]
  ]
  labelOf: item [
    | s |
    mode = #tree ifTrue: [
      s := WriteStream on: String new.
      s nextPutAll: (self pad: (self percent: (item at: 3)) to: 8); nextPutAll: '  '.
      (item at: 2) timesRepeat: [s nextPutAll: '  '].
      s nextPutAll: (result nameOf: (item at: 1) key).
      ^s contents].
    ^(self pad: (self percent: (item selfTotal at: 1)) to: 8) , (self pad: (self percent: (item inclusiveTotal at: 1)) to: 9) ,
      (self pad: ((result callsTo: item name) ifNil: [''] ifNotNil: [:n | n printString]) to: 9) , '  ' , item name
  ]
  functionOfItem: item [
    item isNil ifTrue: [^nil].
    mode = #tree ifTrue: [^data functionNamed: (result nameOf: (item at: 1) key)].
    ^item
  ]
  refresh [
    "vidée d'abord : les libellés des anciens éléments ne sont pas recalculés dans le nouveau mode"
    list items: #().
    list displayBlock: [:item | self labelOf: item].
    list items: (mode = #tree ifTrue: [self treeRows] ifFalse: [self functionRows]).
    list items isEmpty ifFalse: [list selection: 1. self show: (self functionOfItem: list selectedItem)].
    desktop invalidate
  ]
  "--- source annotée de la fonction"
  show: aFunction [
    | m lines costs out |
    shown := aFunction.
    aFunction isNil ifTrue: [^self].
    m := result sourceMethodOf: (result keyOfName: aFunction name).
    costs := Dictionary new.
    aFunction selfCosts keysAndValuesDo: [:l :c | costs at: l put: (costs at: l ifAbsent: [0]) + (c at: 1)].
    aFunction calls do: [:c | costs at: c line put: (costs at: c line ifAbsent: [0]) + (c costs at: 1)].
    out := WriteStream on: (String new: 1024).
    out nextPutAll: aFunction name; nextPutAll: '   propre '; nextPutAll: (self percent: (aFunction selfTotal at: 1));
      nextPutAll: ', cumulé '; nextPutAll: (self percent: (aFunction inclusiveTotal at: 1)).
    (result callsTo: aFunction name) ifNotNil: [:n | out nextPutAll: ', '; print: n; nextPutAll: ' appels'].
    out nl; nl.
    m isNil
      ifTrue: [out nextPutAll: '(pas de source)'; nl]
      ifFalse: [
        lines := m sourceString linesWithFinal.
        1 to: lines size do: [:i | | c |
          c := costs at: aFunction line + i - 1 ifAbsent: [0].
          out nextPutAll: (c = 0 ifTrue: ['         '] ifFalse: [self pad: (self percent: c) to: 9]);
            nextPutAll: ' │ '; nextPutAll: (lines at: i); nl]].
    source text: out contents.
    callees displayBlock: [:c | (self pad: (self percent: (c costs at: 1)) to: 8) , (self pad: c count printString , ' x' to: 10) ,
      '  ligne ' , (c line - aFunction line + 1) printString , '  ' , c callee name].
    callees items: (aFunction calls asArray sort: [:a :b | (a costs at: 1) >= (b costs at: 1)]; yourself).
    desktop invalidate
  ]
  goTo: aFunction [
    mode = #tree ifTrue: [mode := #functions. self refresh].
    list selectItem: aFunction.
    self show: aFunction
  ]
  "--- commandes"
  toggleMode [ mode := mode = #tree ifTrue: [#functions] ifFalse: [#tree]. self refresh ]
  toggleSort [ sortBy := sortBy = #self ifTrue: [#inclusive] ifFalse: [#self]. mode := #functions. self refresh ]
  promptWrite [
    desktop chooseNewFile: 'Écrire le profil (callgrind)' initial: 'profil.callgrind' then: [:path |
      [result writeCallgrind: path. data := result data. desktop message: 'Profil écrit : ' , (Fs absolute: path)]
        on: Error do: [:e | desktop message: 'Erreur : ' , e messageText]]
  ]
  openViewer [
    [desktop message: 'KCachegrind : ' , (result openViewerAt: '/tmp/st-profile.callgrind')]
      on: Error do: [:e | desktop message: 'Erreur : ' , e messageText]
  ]
  showHelp [
    desktop message: 't arbre/fonctions · s tri propre/cumulé · Entrée source / appelé · w callgrind · k KCachegrind'
  ]
]

ProfileCommand extend [
  "le dernier profil dans la fenêtre « Profil » du bureau"
  show [
    last isNil ifTrue: [^RunError signal: 'profile: no profile yet'].
    ProfileViewer openIn: Desktop forCommands on: last.
    ^ShellSilent new
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Application Array Command Desktop Dictionary Error FileError Fs Job ListView OrderedCollection
  Processor ProfileResult Profiler Run RunError ShellSilent Smalltalk SplitView String TextView WriteStream"
