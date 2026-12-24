"Outil du bureau sur le runtime (LispEnvironment, 99-lisp.st) : sources | fonctions (ou globales,
 structures, résultats) | texte"
View subclass: LispBrowserStatus [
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

Application subclass: LispBrowser [
  | env window files list text status title current disasm back |
  Globals := '(globales)'.
  Structs := '(structures)'.
  LispBrowser class >> appName [ ^'Lisp (runtime)' ]
  LispBrowser class >> appDescription [ ^'fonctions, globales et structures du runtime Lisp (lecture)' ]
  LispBrowser class >> appCategory [ ^'Développement' ]
  LispBrowser class >> defineActions: a [
    | act |
    super defineActions: a.
    act := [:n :l :cat :blk | (a name: n label: l do: blk) category: cat; yourself].
    act value: #toggleDisassembly value: 'Source / désassemblage' value: 'Fonction' value: [:b | b toggleDisassembly].
    act value: #callers value: 'Appelants' value: 'Relations' value: [:b | b relatives: #callers label: 'appelants de'].
    act value: #callees value: 'Appelés' value: 'Relations' value: [:b | b relatives: #callees label: 'appelés par'].
    act value: #referencers value: 'Références' value: 'Relations' value: [:b | b relatives: #referencers label: 'références à'].
    act value: #inlinedInto value: 'Inlinée dans' value: 'Relations' value: [:b | b relatives: #inlinedInto label: 'inlinée dans'].
    act value: #goToFunction value: 'Aller à une fonction…' value: 'Navigation' value: [:b | b promptGoTo].
    act value: #backtrace value: 'Pile Lisp' value: 'Navigation' value: [:b | b showBacktrace].
    act value: #goBack value: 'Retour' value: 'Navigation' value: [:b | b goBack].
    act value: #help value: 'Aide' value: 'Aide' value: [:b | b showHelp]
  ]
  LispBrowser class >> defineKeys: k [
    super defineKeys: k.
    #(#('d' #toggleDisassembly) #('c' #callers) #('e' #callees) #('r' #referencers)
      #('i' #inlinedInto) #('/' #goToFunction) #('p' #backtrace) #('Backspace' #goBack) #('?' #help))
      do: [:p | k bind: (p at: 1) to: (p at: 2)]
  ]
  LispBrowser class >> openIn: aDesktop [ ^self runNew: [:app | app openIn: aDesktop] in: aDesktop ]
  start [ self openIn: desktop ]
  promptGoTo [ desktop prompt: 'Fonction :' initial: '' then: [:s | self goTo: s] ]
  showHelp [ ResultViewer open: self helpText title: 'Aide' in: desktop ]
  openIn: aDesktop [
    self attachTo: aDesktop.
    env := LispEnvironment runtime.
    disasm := false.
    title := ''.
    files := ListView new.
    files displayBlock: [:f | (f startsWith: 'st/') ifTrue: [f copyFrom: 4 to: f size] ifFalse: [f]].
    files onSelect: [:f | self selectFile: f].
    files items: env fileNames , {Globals. Structs}.
    list := ListView new.
    list displayBlock: [:x | self labelOf: x].
    list onSelect: [:x | self show: x].
    list onOpen: [:x | self inspect: x].
    text := TextView new.
    text readOnly: true.
    status := LispBrowserStatus new tool: self.
    window := self
      open: ((SplitView vertical: {(SplitView horizontal: {files. list. text}) weights: #(2 2 5); yourself. status}) weights: #(1 -1); yourself)
      title: 'Lisp (runtime)'.
    window menuBlock: [self menuEntries].
    window focusView: files.
    ^self
  ]
  environment [ ^env ]
  window [ ^window ]
  files [ ^files ]
  list [ ^list ]
  text [ ^text ]
  current [ ^current ]
  showsDisassembly [ ^disasm ]
  listTitle [ ^title ]
  labelOf: x [
    (x isKindOf: LispFunctionMirror) ifTrue: [^x name].
    (x isKindOf: LispGlobalMirror) ifTrue: [^x name , ' = ' , x value printString].
    (x isKindOf: LispStructMirror) ifTrue: [^x name].
    ^x printString
  ]
  "contenu de la liste du milieu, avec son titre (ligne d'état)"
  showList: items title: aString [
    title := aString.
    list items: items.
    current := nil.
    text text: ''.
    desktop invalidate
  ]
  selectFile: f [
    f = Globals ifTrue: [^self showList: env globals title: 'globales'].
    f = Structs ifTrue: [^self showList: env structs title: 'structures'].
    self showList: (env functionsInFile: f) title: f
  ]
  show: x [
    current := x.
    text text: (self textOf: x).
    text readOnly: true.
    desktop invalidate
  ]
  textOf: x [
    | s o |
    (x isKindOf: LispFunctionMirror) ifTrue: [
      ^disasm ifTrue: [x disassembly] ifFalse: [x source ifNil: ['; (pas de source : ' , x name , ')'] ifNotNil: [:src | src]]].
    (x isKindOf: LispStructMirror) ifTrue: [^x definitionString].
    (x isKindOf: LispGlobalMirror) ifTrue: [
      s := WriteStream on: String new.
      s nextPutAll: x name; nl.
      s nextPutAll: 'adresse : '; print: x address; nl.
      s nextPutAll: 'valeur : '; print: x value; nl.
      x isHidden ifTrue: [s nextPutAll: 'liaison cachée (let du niveau principal)'; nl].
      x isFolded ifTrue: [s nextPutAll: 'pliée en constante dans une partie du code'; nl].
      o := x object.
      o isNil ifFalse: [s nextPutAll: 'objet : '; nextPutAll: (ToolEval print: o max: 200); nl].
      ^s contents].
    ^x printString
  ]
  statusText [
    current isNil ifTrue: [^title , ' · ' , list items size printString , ' éléments · ? aide'].
    (current isKindOf: LispFunctionMirror) ifTrue: [
      ^current summary , (disasm ifTrue: [' · désassemblage'] ifFalse: [''])].
    (current isKindOf: LispStructMirror) ifTrue: [^current name , ' · ' , current size printString , ' octets · ' , current location].
    ^self labelOf: current
  ]
  toggleDisassembly [ disasm := disasm not. current isNil ifFalse: [self show: current] ]
  relatives: aSymbol label: aString [
    | f |
    (current isKindOf: LispFunctionMirror) ifFalse: [^desktop message: 'Choisir une fonction'].
    f := current.
    back := {title. list items}.
    self showList: (f perform: aSymbol) title: aString , ' ' , f name
  ]
  goBack [ back isNil ifFalse: [self showList: (back at: 2) title: (back at: 1). back := nil] ]
  goTo: aName [
    | f |
    f := env functionNamed: aName.
    f isNil ifTrue: [^desktop message: 'Fonction inconnue : ' , aName].
    back := {title. list items}.
    self showList: {f} title: 'fonction'.
    list selection: 1.
    self show: f
  ]
  inspect: x [
    | o |
    o := (x isKindOf: LispGlobalMirror) ifTrue: [x object ifNil: [x]] ifFalse: [x].
    Inspector inspect: o in: desktop
  ]
  showBacktrace [ ResultViewer open: (env backtrace inject: '' into: [:a :fr | a , fr printString , (String with: Character nl)]) title: 'Pile Lisp' in: desktop ]
  helpText [
    ^'Lisp (runtime) : sources | fonctions | texte
d source / désassemblage    c appelants    e appelés
r références (adresse prise)    i inlinée dans
/ aller à une fonction    p pile Lisp    Retour arrière : liste précédente
Entrée : inspecter (une globale : l''objet qu''elle désigne)
Lecture seule : la compilation Lisp à chaud est retirée (épique #299) ; le runtime se
change par ses modules (Fonctions du runtime, RuntimeUpdate)'
  ]
  menuEntries [ ^self contextMenuEntries ]
]

Eval [ Application register: LispBrowser ]

"requires: Application Array Character Inspector LispEnvironment LispFunctionMirror LispGlobalMirror
  LispStructMirror ListView ResultViewer SplitView String TextView ToolEval View WriteStream"
