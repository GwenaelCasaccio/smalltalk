"Outils sur le runtime écrit en Smalltalk système (épique #299, étape 9, #309) : miroirs des modules
 et de leurs fonctions, navigateur du bureau.

 Un module du runtime (SysRuntime moduleNames) est lu dans son source et analysé une fois (le
 miroir garde l'analyse). Une fonction montre son source Smalltalk système, ses types (pragmas), son
 nom Lisp, ce qui la sert (le code de l'objet de l'amorçage, une mise à jour à chaud, ou le Lisp
 d'origine), ses appelantes et ses appelées (fonctions du module, fonctions Lisp), son Lisp
 d'origine. Le navigateur modifie une fonction par RuntimeUpdate module:method: (99-xsystemzupdate.st :
 vérifiée par les types, validée dans des VM enfants, puis appliquée)."
Object subclass: RuntimeModuleMirror [
  | name source info functions program |
  RuntimeModuleMirror class >> named: aSymbol [
    (SysRuntime moduleNames includes: aSymbol asSymbol) ifFalse: [^SysCompileError new signal: 'module du runtime inconnu : ' , aSymbol].
    ^self new setName: aSymbol asSymbol
  ]
  RuntimeModuleMirror class >> all [ ^SysRuntime moduleNames collect: [:m | self named: m] ]
  setName: aSymbol [ name := aSymbol ]
  name [ ^name ]
  = other [ ^(other isKindOf: RuntimeModuleMirror) and: [other name = name] ]
  hash [ ^name hash ]
  printOn: aStream [ aStream nextPutAll: name ]
  source [ ^source ifNil: [source := SysRuntime sourceOf: name] ]
  "l'analyse du module (SysModuleInfo : fonctions, arbres, pragmas)"
  info [ ^info ifNil: [program := SysAnalyzer analyze: self source. info := program moduleNamed: name] ]
  "le programme analysé : le module, et les modules qu'il inclut (SysRtBase)"
  program [ self info. ^program ]
  "les fonctions, par sélecteur"
  functions [
    functions isNil ifTrue: [
      functions := ((self info functions values collect: [:f | RuntimeFunctionMirror module: self function: f])
        asSortedCollection: [:a :b | a selector <= b selector]) asArray].
    ^functions
  ]
  functionAt: aSelector [ ^self functions detect: [:f | f selector = aSelector asSymbol] ifNone: [nil] ]
  "la fonction de ce module qui porte ce nom Lisp, ou ce nom d'unité (Module>>sélecteur)"
  functionNamed: aString [
    ^self functions detect: [:f | f lispName = aString or: [f unitName = aString]] ifNone: [nil]
  ]
  "{fonctions Lisp appelées. globales. fonctions du module appelées. …} (SysCompiler>>scan:)"
  scanOf: aSysFunction [ ^SysCompiler new scanOf: aSysFunction program: self program ]
]

Object subclass: RuntimeFunctionMirror [
  | module function scan |
  RuntimeFunctionMirror class >> module: aModuleMirror function: aSysFunction [ ^self new setModule: aModuleMirror function: aSysFunction ]
  "la fonction du runtime servie sous ce nom Lisp (ou Module>>sélecteur), nil si aucun module ne l'a"
  RuntimeFunctionMirror class >> named: aString [
    | i |
    i := aString indexOfSubstring: '>>'.
    (i > 0 and: [SysRuntime moduleNames includes: (aString copyFrom: 1 to: i - 1) asSymbol]) ifTrue: [
      ^(RuntimeModuleMirror named: (aString copyFrom: 1 to: i - 1)) functionAt: (aString copyFrom: i + 2 to: aString size)].
    "le module se trouve par le pragma dans son texte : seul celui-là est analysé"
    SysRuntime moduleNames do: [:m |
      ((SysRuntime sourceOf: m) includesSubstring: '<lisp: ''' , aString , '''>') ifTrue: [^(RuntimeModuleMirror named: m) functionNamed: aString]].
    ^nil
  ]
  setModule: aModuleMirror function: aSysFunction [ module := aModuleMirror. function := aSysFunction ]
  module [ ^module ]
  function [ ^function ]
  selector [ ^function selector ]
  lispName [ ^function lispName ]
  "nom comme celui d'un miroir de fonction Lisp (LispFunctionMirror) : le nom Lisp, sinon Module>>sélecteur ;
   l'appelant d'un passage (RuntimeHit>>caller) est l'un ou l'autre"
  name [ ^self lispName ifNil: [self unitName] ]
  unitName [ ^module name , '>>' , self selector ]
  = other [ ^(other isKindOf: RuntimeFunctionMirror) and: [other module = module and: [other selector = self selector]] ]
  hash [ ^self selector hash ]
  printOn: aStream [ aStream nextPutAll: self unitName ]
  "texte de la méthode dans le source du module"
  source [ ^module source copyFrom: function node start + 1 to: function node stop ]
  "types déclarés : sélecteur, arguments et résultat (Word par défaut)"
  signature [
    | types ret s |
    types := Dictionary new. ret := 'Word'.
    function typePragmas do: [:p |
      p selector == #arg:type: ifTrue: [types at: p arguments first asSymbol put: (p arguments at: 2)].
      p selector == #returns: ifTrue: [ret := p arguments first]].
    s := WriteStream on: String new.
    s nextPutAll: self selector.
    function argumentNames isEmpty ifFalse: [
      s nextPutAll: ' ('.
      function argumentNames doWithIndex: [:a :i |
        i > 1 ifTrue: [s nextPutAll: ', '].
        s nextPutAll: a; nextPutAll: ': '; nextPutAll: (types at: a ifAbsent: ['Word'])].
      s nextPutAll: ')'].
    s nextPutAll: ' → '; nextPutAll: ret.
    ^s contents
  ]
  "la fonction Lisp de ce nom : celle de l'objet de l'amorçage, le renvoi d'une mise à jour, ou le
   Lisp d'origine (les petites fonctions que le Lisp inline restent en Lisp)"
  lispMirror [ ^LispEnvironment runtime functionNamed: (self lispName ifNil: [self unitName]) ]
  "#boot (code de l'objet de l'amorçage), #patched (renvoi vers une mise à jour à chaud ou une
   traduction installée), #lisp (Lisp d'origine), #inlined (aide sans nom Lisp, inlinée)"
  state [
    | m |
    m := self lispMirror.
    m isNil ifTrue: [^#inlined].
    "(le renvoi est chargé à la place de la définition : dans le fichier de l'objet de l'amorçage)"
    (m source notNil and: [m source endsWith: '(' , self unitName , (self argumentsText) , '))']) ifTrue: [^#patched].
    "(l'entrée du nom Lisp saute à une version de cette fonction : SysCompiler forward:entry:)"
    (self jumpTargetOf: m) ifNotNil: [:t | ((LispEnvironment runtime functionAt: t) ifNil: [nil] ifNotNil: [:g | g name]) = self unitName ifTrue: [^#patched]].
    m fileName = ('boot/' , module name) ifTrue: [^self lispName isNil ifTrue: [#inlined] ifFalse: [#boot]].
    ^#lisp
  ]
  argumentsText [ ^function argumentNames inject: '' into: [:a :n | a , ' ' , n] ]
  "la cible du saut à l'entrée de la fonction Lisp m, ou nil"
  jumpTargetOf: m [
    | i |
    i := LispEnvironment runtime instructionAt: m entry.
    ^i first = (SysCompiler opcodes at: #jump) ifTrue: [i at: 2] ifFalse: [nil]
  ]
  "le Lisp que cette fonction a remplacé (nil pour une aide sans nom Lisp)"
  originalLisp [
    | env m |
    self lispName isNil ifTrue: [^nil].
    env := LispEnvironment runtime.
    m := env functionNamed: '(lisp) ' , self lispName.
    m notNil ifTrue: [^m source].
    m := env functionNamed: self lispName.
    ^(m notNil and: [((m fileName ifNil: ['']) startsWith: 'boot/') not]) ifTrue: [m source] ifFalse: [nil]
  ]
  scan [ ^scan ifNil: [scan := module scanOf: function] ]
  "fonctions du module appelées, puis fonctions Lisp appelées (miroirs Lisp)"
  callees [
    | env r |
    env := LispEnvironment runtime.
    r := OrderedCollection new.
    (self scan at: 3) do: [:g | r add: ((g module name = module name ifTrue: [module] ifFalse: [RuntimeModuleMirror named: g module name]) functionAt: g selector)].
    ((self scan at: 1) asSortedCollection: [:a :b | a <= b]) do: [:n | (env functionNamed: n) ifNotNil: [:m | r add: m]].
    ^r asArray
  ]
  "les fonctions qui l'appellent : celles du runtime en Smalltalk système (par leur code dans
   l'objet de l'amorçage ou leur nom d'unité), sinon les fonctions Lisp"
  callers [
    | m |
    m := self lispMirror.
    m isNil ifTrue: [^(module functions select: [:f | (f scan at: 3) includes: function]) asArray].
    ^(m callers collect: [:c | (RuntimeFunctionMirror forLisp: c) ifNil: [c]]) asArray
  ]
  RuntimeFunctionMirror class >> forLisp: aLispMirror [
    | file |
    file := aLispMirror fileName ifNil: [''].
    (file startsWith: 'boot/') ifTrue: [^(RuntimeModuleMirror named: (file copyFrom: 6 to: file size)) functionNamed: aLispMirror name].
    ((aLispMirror name indexOfSubstring: '>>') > 0) ifTrue: [^self named: aLispMirror name].
    ^nil
  ]
  "la mise à jour à chaud qui remplace cette fonction par aString (RuntimeUpdate : validate, apply)"
  updateTo: aString [ ^RuntimeUpdate module: module name method: aString ]
  summary [ ^self unitName , ' · ' , (self lispName ifNil: ['(inlinée)']) , ' · ' , self state , ' · ' , self signature ]
]

"--- points d'arrêt sur une fonction du runtime. Le runtime ne s'arrête pas dans la VM où tourne
 l'outil : un point d'arrêt note chaque passage sans arrêter (comme une sonde, 99-lispprobes.st,
 dans le même tampon, lu par RuntimeProbe drain) : les trois premiers arguments et l'adresse de
 retour dans l'appelante, rapportée à sa fonction et à sa ligne (une fonction de l'objet de
 l'amorçage porte les lignes du source de son module : la ligne du source Smalltalk système).
 Posé, le nom Lisp de la fonction devient une enveloppe qui note puis appelle sa version compilée
 par une mise à jour (SysRuntimePatch du texte actuel) ; retiré, le renvoi vers cette version.
   b := RuntimeBreakpoint on: 'send-dnu-message!'.
   (b during: [3 zork]) first caller     la fonction du runtime qui l'a appelée"
Object subclass: RuntimeBreakpoint [
  | function id hits |
  RuntimeBreakpoint class >> on: aNameOrMirror [
    | f |
    f := (aNameOrMirror isKindOf: RuntimeFunctionMirror) ifTrue: [aNameOrMirror] ifFalse: [RuntimeFunctionMirror named: aNameOrMirror].
    f isNil ifTrue: [^SysCompileError new signal: 'fonction du runtime inconnue : ' , aNameOrMirror printString].
    f lispName isNil ifTrue: [^SysCompileError new signal: f printString , ' n''a pas de nom Lisp (fonction inlinée)'].
    ^self new setFunction: f
  ]
  setFunction: f [ function := f. hits := OrderedCollection new ]
  function [ ^function ]
  id [ ^id ]
  hits [ ^hits asArray ]
  count [ ^hits size ]
  keep [ ^1000 ]
  isInstalled [ ^id notNil ]
  printOn: aStream [ aStream nextPutAll: 'RuntimeBreakpoint '; print: function ]
  params [ ^(LispEnvironment runtime functionNamed: function lispName) params ]
  "un mot par argument noté : un objet par son oid décalé (pair), un SmallInteger tel quel (impair),
   un autre immédiat 0 ; un argument Word tel quel (expression du dialecte)"
  recordOf: aName [
    | types |
    types := Dictionary new.
    function function typePragmas do: [:p | p selector == #arg:type: ifTrue: [types at: p arguments first asString put: (p arguments at: 2)]].
    ^(types at: aName ifAbsent: ['Word']) = 'Oop'
      ifTrue: ['((Lisp call: ''ptr?'' with: ' , aName , ') ifTrue: [(Memory at: ' , aName , ' + 8) << 1] ifFalse: [(' , aName , ' bitAnd: 1) = 1 ifTrue: [' , aName , '] ifFalse: [0]])']
      ifFalse: [aName]
  ]
  isObjectArgument: k [
    | n |
    n := function function argumentNames at: k ifAbsent: [^false].
    function function typePragmas do: [:p | (p selector == #arg:type: and: [p arguments first asString = n asString]) ifTrue: [^(p arguments at: 2) = 'Oop']].
    ^false
  ]
  "l'enveloppe, un module du dialecte : note le passage (les trois premiers arguments, l'appelante :
   le cadre est celui de l'appel du nom Lisp, dont l'entrée saute ici), puis appelle la version
   compilée de la fonction"
  wrapperModule [ ^'SysBreakpoint' , id printString ]
  wrapperSelector [
    | ns |
    ns := function function argumentNames.
    ^ns isEmpty ifTrue: ['run'] ifFalse: [ns inject: '' into: [:a :n | a , n , ':']]
  ]
  wrapperText [
    | ns s |
    ns := function function argumentNames collect: [:n | n asString].
    s := WriteStream on: String new.
    s nextPutAll: 'SysModule subclass: '; nextPutAll: self wrapperModule; nextPutAll: ' ['; nl.
    s nextPutAll: '  '; nextPutAll: self wrapperModule; nextPutAll: ' class >>'.
    ns isEmpty ifTrue: [s nextPutAll: ' run'].
    ns do: [:n | s space; nextPutAll: n; nextPutAll: ': '; nextPutAll: n].
    s nextPutAll: ' ['; nl; nextPutAll: '    Lisp call: ''probe-record!'' with: '; print: id.
    1 to: 3 do: [:k | s nextPutAll: ' with: ('; nextPutAll: (k <= ns size ifTrue: [self recordOf: (ns at: k)] ifFalse: ['0']); nextPut: $)].
    s nextPutAll: ' with: (Lisp call: ''dbg-caller-ip'' with: Memory framePointer).'; nl.
    s nextPutAll: '    ^Lisp call: '''; nextPutAll: function unitName; nextPutAll: ''''.
    ns do: [:n | s nextPutAll: ' with: '; nextPutAll: n].
    s nl; nextPutAll: '  ]'; nl; nextPut: $].
    ^s contents
  ]
  "l'entrée du nom Lisp saute à anEntry (CODE_PATCH, aucun Lisp compilé)"
  jumpTo: anEntry [
    | env m |
    env := LispEnvironment runtime.
    m := env functionNamed: function lispName.
    m isNil ifTrue: [^SysCompileError new signal: 'fonction Lisp inconnue : ' , function lispName].
    env instructionAt: m entry put: {SysCompiler opcodes at: #jump. anEntry. 0}.
    env reset
  ]
  install [
    | st u |
    self isInstalled ifTrue: [^self].
    function state == #patched ifFalse: [(SysRuntimePatch module: function module name method: function source) install].
    RuntimeProbe drain.
    st := RuntimeProbe state.
    id := st at: #nextId.
    st at: #nextId put: id + 1.
    (st at: #probes) add: self.
    u := [SysCompiler new load: self wrapperText named: 'point d''arrêt ' , function unitName]
      ifCurtailed: [(st at: #probes) remove: self ifAbsent: [nil]. id := nil].
    self jumpTo: (u entryOf: self wrapperModule , '>>' , self wrapperSelector).
    LispEnvironment runtime call: 'run-retune!'
  ]
  "lit les passages en attente, puis l'entrée du nom Lisp saute de nouveau à la version compilée"
  remove [
    self isInstalled ifFalse: [^self].
    RuntimeProbe drain.
    self jumpTo: (LispEnvironment runtime functionNamed: function unitName) entry.
    LispEnvironment runtime call: 'run-retune!'.
    (RuntimeProbe state at: #probes) remove: self ifAbsent: [nil].
    id := nil
  ]
  "pose le point le temps de aBlock ; rend les passages"
  during: aBlock [
    self install.
    [aBlock value] ensure: [self remove].
    ^self hits
  ]
  accept: words [
    hits add: (RuntimeBreakpointHit breakpoint: self words: words).
    hits size > self keep ifTrue: [hits removeFirst]
  ]
]

"un passage : arguments, appelante et sa ligne"
Object subclass: RuntimeBreakpointHit [
  | breakpoint words caller line |
  RuntimeBreakpointHit class >> breakpoint: b words: anArray [ ^self new setBreakpoint: b words: anArray ]
  setBreakpoint: b words: anArray [ breakpoint := b. words := anArray ]
  breakpoint [ ^breakpoint ]
  rawArguments [ ^words copyFrom: 1 to: 3 ]
  "un SmallInteger, un objet retrouvé par son oid (classes, sélecteurs, méthodes : RuntimeProbe
   objectWithOid:), sinon l'oid ; un argument Word : le mot"
  arguments [
    ^(1 to: (breakpoint params size min: 3)) asArray collect: [:k | | w |
      w := words at: k.
      (breakpoint isObjectArgument: k)
        ifTrue: [(w bitAnd: 1) = 1 ifTrue: [w bitShift: -1] ifFalse: [(RuntimeProbe objectWithOid: (w bitShift: -1)) ifNil: [w bitShift: -1]]]
        ifFalse: [w]]
  ]
  callerAddress [ ^words at: 4 ]
  "la fonction appelante : un miroir du runtime si un module la sert, sinon un miroir Lisp"
  caller [
    | m |
    caller isNil ifTrue: [
      m := LispEnvironment runtime functionAt: self callerAddress.
      caller := m isNil ifTrue: [nil] ifFalse: [(RuntimeFunctionMirror forLisp: m) ifNil: [m]]].
    ^caller
  ]
  "ligne de l'appel dans le source de l'appelante (module ou fichier Lisp ; 0 si inconnue)"
  line [ ^line ifNil: [line := LispEnvironment runtime call: 'dbg-line-at' with: {self callerAddress}] ]
  "le texte de cette ligne, pour une appelante servie par un module"
  sourceLine [
    | lines |
    (self caller isKindOf: RuntimeFunctionMirror) ifFalse: [^nil].
    lines := self caller module source splitLines.
    ^(self line between: 1 and: lines size) ifTrue: [(lines at: self line) trimSeparators] ifFalse: [nil]
  ]
  printOn: aStream [
    aStream print: breakpoint function; nextPutAll: ' '; print: self arguments; nextPutAll: ' depuis '; print: self caller; nextPutAll: ':'; print: self line
  ]
]

SysCompiler extend [
  "le parcours d'une fonction de aProgram (SysCompiler>>scan:)"
  scanOf: f program: aProgram [
    program := aProgram.
    ^self scanOf: f
  ]
]

"--- outil du bureau : modules | fonctions (ou appelantes, appelées) | source"
View subclass: RuntimeBrowserStatus [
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

Application subclass: RuntimeBrowser [
  | window modules list text status title current showLisp back validating lastReport breakpoints |
  RuntimeBrowser class >> appName [ ^'Fonctions du runtime' ]
  RuntimeBrowser class >> appDescription [ ^'modules du runtime : fonctions, types, appelants ; mise à jour à chaud validée' ]
  RuntimeBrowser class >> appCategory [ ^'Développement' ]
  RuntimeBrowser class >> defineActions: a [
    | act browsing |
    super defineActions: a.
    browsing := [:b | b isEditing not].
    act := [:n :l :cat :blk | ((a name: n label: l do: blk) category: cat; yourself) enabled: browsing; yourself].
    (a name: #accept label: 'Valider et appliquer' do: [:b | b accept]) category: 'Fonction'.
    act value: #toggleLisp value: 'Lisp d''origine / Smalltalk système' value: 'Fonction' value: [:b | b toggleLisp].
    act value: #callers value: 'Appelantes' value: 'Relations' value: [:b | b relatives: #callers label: 'appelantes de'].
    act value: #callees value: 'Fonctions appelées' value: 'Relations' value: [:b | b relatives: #callees label: 'appelées par'].
    act value: #toggleBreak value: 'Point d''arrêt (poser / retirer)' value: 'Fonction' value: [:b | b toggleBreak].
    act value: #showHits value: 'Historique des passages' value: 'Fonction' value: [:b | b showHits].
    act value: #goToFunction value: 'Chercher une fonction…' value: 'Navigation' value: [:b | b promptGoTo].
    act value: #goBack value: 'Retour' value: 'Navigation' value: [:b | b goBack].
    act value: #help value: 'Mode d''emploi' value: 'Aide' value: [:b | b showHelp]
  ]
  RuntimeBrowser class >> defineKeys: k [
    super defineKeys: k.
    #(#('Ctrl-S' #accept) #('b' #toggleBreak) #('h' #showHits) #('l' #toggleLisp) #('c' #callers) #('e' #callees) #('/' #goToFunction) #('Backspace' #goBack) #('?' #help))
      do: [:p | k bind: (p at: 1) to: (p at: 2)]
  ]
  RuntimeBrowser class >> openIn: aDesktop [ ^self runNew: [:app | app openIn: aDesktop] in: aDesktop ]
  start [ self openIn: desktop ]
  promptGoTo [ desktop prompt: 'Fonction (nom Lisp ou Module>>sélecteur) :' initial: '' then: [:s | self goTo: s] ]
  showHelp [ ResultViewer open: self helpText title: 'Aide' in: desktop ]
  openIn: aDesktop [
    self attachTo: aDesktop.
    showLisp := false.
    validating := true.
    title := ''.
    modules := ListView new.
    modules onSelect: [:m | self selectModule: m].
    modules items: RuntimeModuleMirror all.
    list := ListView new.
    list displayBlock: [:x | self labelOf: x].
    list onSelect: [:x | self show: x].
    text := TextView new.
    text readOnly: true.
    status := RuntimeBrowserStatus new tool: self.
    window := self
      open: ((SplitView vertical: {(SplitView horizontal: {modules. list. text}) weights: #(2 3 6); yourself. status}) weights: #(1 -1); yourself)
      title: 'Fonctions du runtime'.
    window menuBlock: [self contextMenuEntries].
    window focusView: modules.
    ^self
  ]
  window [ ^window ]
  modules [ ^modules ]
  list [ ^list ]
  text [ ^text ]
  current [ ^current ]
  listTitle [ ^title ]
  showsLisp [ ^showLisp ]
  lastReport [ ^lastReport ]
  "points d'arrêt posés depuis l'outil (fonction -> point)"
  breakpoints [ ^breakpoints ifNil: [breakpoints := Dictionary new] ]
  breakpointOf: f [ ^self breakpoints at: f ifAbsent: [nil] ]
  toggleBreak [
    | b err |
    (current isKindOf: RuntimeFunctionMirror) ifFalse: [^desktop message: 'Choisir une fonction du runtime'].
    b := self breakpointOf: current.
    b notNil ifTrue: [b remove. self breakpoints removeKey: current. ^desktop message: 'Point retiré : ' , current unitName].
    [b := RuntimeBreakpoint on: current. b install] on: Error do: [:e | err := e messageText].
    err isNil ifFalse: [^desktop message: 'Erreur : ' , err].
    self breakpoints at: current put: b.
    desktop message: 'Point posé : ' , current unitName
  ]
  "passages du point de la fonction, lus dans le tampon des sondes"
  hitsText [
    | b s |
    b := self breakpointOf: current.
    b isNil ifTrue: [^nil].
    RuntimeProbe drain.
    s := WriteStream on: String new.
    b hits do: [:h | s print: h. h sourceLine ifNotNil: [:l | s nextPutAll: '  — '; nextPutAll: l]. s nl].
    ^s contents
  ]
  showHits [
    | t |
    t := self hitsText.
    t isNil ifTrue: [^desktop message: 'Pas de point d''arrêt sur cette fonction'].
    ResultViewer open: t title: 'Passages' in: desktop
  ]
  "false : Ctrl-S applique sans la validation dans des VM enfants (tests)"
  validating: aBoolean [ validating := aBoolean ]
  labelOf: x [
    (x isKindOf: RuntimeFunctionMirror) ifTrue: [^x selector , (x lispName ifNil: [''] ifNotNil: [:n | '  (' , n , ')'])].
    (x isKindOf: LispFunctionMirror) ifTrue: [^x name , '  [Lisp]'].
    ^x printString
  ]
  showList: items title: aString [
    title := aString.
    list items: items.
    current := nil.
    text text: ''.
    desktop invalidate
  ]
  selectModule: m [ self showList: m functions title: m name ]
  show: x [
    current := x.
    text text: (self textOf: x).
    text readOnly: self isEditable not.
    desktop invalidate
  ]
  textOf: x [
    (x isKindOf: RuntimeFunctionMirror) ifTrue: [
      ^showLisp
        ifTrue: [x originalLisp ifNil: ['; (pas de Lisp d''origine : ' , x unitName , ')']]
        ifFalse: [x source]].
    (x isKindOf: LispFunctionMirror) ifTrue: [^x source ifNil: ['; (pas de source : ' , x name , ')']].
    ^x printString
  ]
  "le source Smalltalk système d'une fonction qui a un nom Lisp : modifiable"
  isEditable [ ^(current isKindOf: RuntimeFunctionMirror) and: [showLisp not and: [current lispName notNil]] ]
  isEditing [ ^self isEditable and: [window focusView == text] ]
  "le texte devient la nouvelle version de la fonction : vérifié par les types, validé dans des VM
   enfants (sauf validating: false), puis appliqué"
  accept [
    | u err f |
    self isEditable ifFalse: [^desktop message: 'Rien à appliquer (source d''une fonction qui a un nom Lisp)'].
    f := current.
    u := f updateTo: text text.
    [validating
      ifTrue: [lastReport := u validateAndApply. lastReport accepted ifFalse: [^desktop message: 'Refusée : ' , lastReport reason]]
      ifFalse: [u install]]
      on: Error do: [:e | err := e messageText].
    err isNil ifFalse: [^desktop message: 'Erreur : ' , err].
    desktop message: 'Appliquée : ' , f unitName.
    self show: f
  ]
  statusText [
    current isNil ifTrue: [^title , ' · ' , list items size printString , ' éléments · ? aide'].
    (current isKindOf: RuntimeFunctionMirror) ifTrue: [
      ^current summary , (showLisp ifTrue: [' · Lisp d''origine'] ifFalse: [''])
        , ((self breakpointOf: current) ifNil: [''] ifNotNil: [:b | ' · point d''arrêt : ' , b count printString , ' passages'])].
    (current isKindOf: LispFunctionMirror) ifTrue: [^current summary].
    ^self labelOf: current
  ]
  toggleLisp [ showLisp := showLisp not. current isNil ifFalse: [self show: current] ]
  relatives: aSymbol label: aString [
    | f |
    (current isKindOf: RuntimeFunctionMirror) ifFalse: [^desktop message: 'Choisir une fonction du runtime'].
    f := current.
    back := {title. list items}.
    self showList: (f perform: aSymbol) title: aString , ' ' , f unitName
  ]
  goBack [ back isNil ifFalse: [self showList: (back at: 2) title: (back at: 1). back := nil] ]
  goTo: aName [
    | f |
    f := RuntimeFunctionMirror named: aName.
    f isNil ifTrue: [^desktop message: 'Fonction du runtime inconnue : ' , aName].
    back := {title. list items}.
    self showList: {f} title: 'fonction'.
    list selection: 1.
    self show: f
  ]
  helpText [
    ^'Fonctions du runtime (Smalltalk système) : modules | fonctions | source
l Lisp d''origine / source Smalltalk système    c appelantes    e appelées
/ chercher une fonction (nom Lisp ou Module>>sélecteur)    Retour arrière : liste précédente
b point d''arrêt : chaque passage est noté sans arrêter le runtime (arguments, appelante, ligne) ;
h passages (un appel inliné ne passe pas par le point)
Ligne d''état : nom Lisp, ce qui la sert (boot : objet de l''amorçage, patched : mise à jour à
chaud, lisp : Lisp d''origine, inlined : aide inlinée), types
Source d''une fonction qui a un nom Lisp : modifiable ; Ctrl-S la vérifie par les types, la valide
dans des VM enfants (même charge rejouée, tas cohérent) puis l''applique'
  ]
]

Eval [ Application register: RuntimeBrowser ]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Application Array Dictionary Error LispEnvironment LispFunctionMirror ListView Object
  OrderedCollection ResultViewer RuntimeProbe RuntimeUpdate SplitView String SysAnalyzer SysCompileError
  SysCompiler SysRuntime SysRuntimePatch TextView View WriteStream"
