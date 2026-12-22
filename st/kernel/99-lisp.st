"Miroirs du Lisp (plan du Lisp vivant, étape 3) : le runtime Lisp vu depuis Smalltalk, en lecture
 seule, par la prim 245 (st/56-lispmirror.lisp : métadonnées de débogage du compilateur Lisp,
 debug.lisp). Lisp = LispEnvironment runtime (globale). Fonctions (source, désassemblage,
 paramètres, locaux, appelants, appelés, références, inlinées), globales (valeur, objet
 Smalltalk désigné), structures (champs, description d'une adresse), pile Lisp en cours.
 Refusés dans un conteneur (la primitive y échoue : erreur). LispBrowser : outil du bureau
 « Lisp (runtime) »."

Error subclass: LispError [
]

Object subclass: LispEnvironment [
  | infos globalInfos structInfos globalIndex |
  Runtime := nil.
  LispEnvironment class >> runtime [ Runtime isNil ifTrue: [Runtime := self new]. ^Runtime ]
  LispEnvironment class >> primQuery: k with: x [
    <primitive: #lispEnvironmentQueryWith>
    ^LispError new signal: 'Lisp metadata unavailable'
  ]
  LispEnvironment class >> primCompile: aSource name: aName line: aLine [
    <primitive: #lispEnvironmentCompileNameLine>
    ^LispError new signal: 'Lisp compilation unavailable'
  ]
  query: k with: x [ ^LispEnvironment primQuery: k with: x ]

  "compilation à l'exécution (étape 5) : l'unité (fonctions, globales, structures, expressions)
   est compilée contre le runtime puis exécutée ; rend la valeur de sa dernière forme (mot), ou
   LispError. Une fonction redéfinie remplace l'ancienne partout ; ses dépendants (inlining,
   globales pliées, arité) sont recompilés. Le code est partagé par tous les mondes."
  evaluate: aString [ ^self load: aString named: 'evaluate' ]
  load: aString named: aName [ ^self load: aString named: aName line: 1 ]
  "texte commençant à la ligne aLine de la source aName (fonction recompilée depuis son
   fichier : mêmes source et numéros de ligne). Une unité qui définit quelque chose (fonctions,
   globales) est notée dans le journal (ChangeLog, sessions interactives) : rejouée au démarrage"
  load: aString named: aName line: aLine [
    | r nf ng |
    nf := self functionCount.
    ng := self globalCount.
    r := LispEnvironment primCompile: aString name: aName line: aLine.
    self reset.
    (r at: 1) ifFalse: [^LispError new signal: (r at: 2)].
    (self functionCount > (nf + 1) or: [self globalCount > ng]) ifTrue: [self journal: aString named: aName line: aLine].
    ^r at: 2
  ]
  journal: aString named: aName line: aLine [
    ChangeLog append: 'Eval [ Lisp load: ' , (Changes literal: aString) , ' named: ' , (Changes literal: aName) , ' line: ' , aLine printString , ' ]' , ChangeLog nl
  ]
  "compilateur des unités (étape 8) : le compilateur Lisp écrit en Lisp (true) ou le service de
   la VM, compilateur Rust (false, par défaut) ; même code produit. Rend le réglage d'avant"
  useLispCompiler: aBoolean [ | r | r := self query: 23 with: aBoolean. self reset. ^r ]
  usesLispCompiler [ ^self query: 23 with: nil ]
  "traces (étape 6) : appels comptés ; bavard : chaque appel écrit sur la sortie"
  trace: aName verbose: aBoolean [
    | r |
    r := self query: 20 with: {aName asString. aBoolean}.
    self reset.
    r == true ifFalse: [^LispError new signal: r].
    ^true
  ]
  untrace: aName [ | r | r := self query: 21 with: aName asString. self reset. ^r ]
  traceCountOf: aName [ | n | n := self query: 19 with: aName asString. ^n < 0 ifTrue: [nil] ifFalse: [n] ]
  resetTrace: aName [ ^self query: 22 with: aName asString ]
  "descriptions gardées oubliées (code ajouté)"
  reset [ infos := nil. globalInfos := nil. structInfos := nil. globalIndex := nil ]
  name [ ^'Lisp runtime' ]
  printOn: aStream [ aStream nextPutAll: 'Lisp runtime' ]

  "fonctions (0 = main) ; les descriptions sont gardées (le code ne change pas)"
  functionCount [ ^self query: 0 with: nil ]
  infoOf: i [
    infos isNil ifTrue: [infos := Array new: self functionCount].
    (infos at: i + 1) isNil ifTrue: [infos at: i + 1 put: (self query: 1 with: i)].
    ^infos at: i + 1
  ]
  function: i [ ^LispFunctionMirror env: self index: i ]
  functions [ | r | r := Array new: self functionCount. 1 to: r size do: [:i | r at: i put: (self function: i - 1)]. ^r ]
  functionNamed: aString [ | i | i := self query: 13 with: aString asString. ^i < 0 ifTrue: [nil] ifFalse: [self function: i] ]
  functionAt: anAddress [ | i | i := self query: 12 with: anAddress. ^i < 0 ifTrue: [nil] ifFalse: [self function: i] ]
  "fonctions de cette source, dans l'ordre des lignes ; une fonction redéfinie depuis son fichier
   (trace, modification) y apparaît une fois, dans sa définition la plus récente"
  functionsInFile: aName [
    | byName |
    byName := Dictionary new.
    self functions do: [:f | f fileName = aName ifTrue: [byName at: f name put: f]].
    ^byName values asArray sort: [:a :b | a line <= b line]; yourself
  ]
  fileNames [ ^self query: 11 with: nil ]
  indicesToFunctions: anArray [ ^anArray collect: [:i | self function: i] ]
  callersOf: i [ ^self indicesToFunctions: (self query: 14 with: i) ]
  calleesOf: i [ ^self indicesToFunctions: (self query: 15 with: i) ]
  referencersOf: i [ ^self indicesToFunctions: (self query: 16 with: i) ]
  sourceOf: i [ ^self query: 2 with: i ]
  disassemblyOf: i [ ^self query: 3 with: i ]

  "globales (index = cellule)"
  globalCount [ ^self query: 4 with: nil ]
  globalInfoOf: i [
    globalInfos isNil ifTrue: [globalInfos := Array new: self globalCount].
    (globalInfos at: i + 1) isNil ifTrue: [globalInfos at: i + 1 put: (self query: 5 with: i)].
    ^globalInfos at: i + 1
  ]
  global: i [ ^LispGlobalMirror env: self index: i ]
  globals [ | r | r := Array new: self globalCount. 1 to: r size do: [:i | r at: i put: (self global: i - 1)]. ^r ]
  "par une table nom -> cellule, refaite quand le nombre de globales change (la première du nom)"
  globalNamed: aString [
    | n i |
    n := self globalCount.
    (globalIndex isNil or: [(globalIndex at: #count ifAbsent: [-1]) ~= n]) ifTrue: [
      globalInfos := nil.
      globalIndex := Dictionary new: n * 2.
      n - 1 to: 0 by: -1 do: [:k | globalIndex at: ((self globalInfoOf: k) at: 1) put: k].
      globalIndex at: #count put: n].
    i := globalIndex at: aString asString ifAbsent: [nil].
    ^i isNil ifTrue: [nil] ifFalse: [self global: i]
  ]
  globalValueOf: i [ ^self query: 6 with: i ]
  "écrit le mot n (SmallInteger) dans la globale nommée et rend l'ancien (épique #299, étape 10g : au
   lieu d'évaluer (set! g n)) ; refusé pour une globale inconnue, pliée ou cachée (lue comme une
   constante par du code). Sans table des noms : n'oublie pas les descriptions gardées"
  "appelle la fonction nommée avec des SmallInteger (0 à 4) et rend son mot (épique #299, étape
   10g : au lieu d'évaluer (f a b), sans compilation) ; LispError si elle est inconnue ou d'une
   autre arité. args : un SmallInteger, ou un tableau de 0 à 4"
  call: aName [ ^self call: aName with: #() ]
  call: aName with: args [
    | r |
    r := self query: 29 with: {aName asString. (args isKindOf: Array) ifTrue: [args] ifFalse: [{args}]}.
    r isNil ifTrue: [^LispError new signal: aName asString , ': unknown function, or other arity'].
    ^r
  ]
  swapGlobal: aName with: n [
    | r |
    r := self query: 28 with: {aName asString. n}.
    r isNil ifTrue: [^LispError new signal: aName asString , ': unknown or folded global'].
    ^r
  ]
  "instruction du code de la VM à une adresse, {opcode. a. b} (SysCompiler opcodes), et son
   écriture (CODE_PATCH : le code natif est jeté) : une sonde change l'entrée d'un point en saut,
   puis la remet (épique #299, étape 10g, sans compiler de Lisp) ; LispError hors du code"
  instructionAt: anAddress [
    | r |
    r := (0 to: 2) collect: [:i | self query: 30 with: {anAddress. i}].
    (r includes: nil) ifTrue: [^LispError new signal: anAddress printString , ': outside the code'].
    ^r asArray
  ]
  instructionAt: anAddress put: anArray [
    (self query: 31 with: {anAddress} , anArray asArray) isNil
      ifTrue: [^LispError new signal: anAddress printString , ': instruction refused'].
    ^anArray
  ]

  "structures"
  structCount [ ^self query: 7 with: nil ]
  structInfoOf: i [
    structInfos isNil ifTrue: [structInfos := Array new: self structCount].
    (structInfos at: i + 1) isNil ifTrue: [structInfos at: i + 1 put: (self query: 8 with: i)].
    ^structInfos at: i + 1
  ]
  struct: i [ ^LispStructMirror env: self index: i ]
  structs [ | r | r := Array new: self structCount. 1 to: r size do: [:i | r at: i put: (self struct: i - 1)]. ^r ]
  structNamed: aString [
    | s |
    s := aString asString.
    0 to: self structCount - 1 do: [:i | ((self structInfoOf: i) at: 1) = s ifTrue: [^self struct: i]].
    ^nil
  ]

  "mémoire : zone [0, heap-end) du Lisp (nil ailleurs)"
  read: anAddress [ ^self query: 18 with: anAddress ]
  describe: anAddress as: aStructName [ ^self query: 17 with: {anAddress. aStructName asString} ]
  objectAt: anAddress [ ^anAddress isInteger ifTrue: [self query: 10 with: anAddress] ifFalse: [nil] ]

  "pile Lisp en cours, du plus interne (la primitive) au plus externe (main)"
  backtrace [ ^(self query: 9 with: nil) collect: [:data | LispFrameMirror env: self data: data] ]
]

Object subclass: LispFunctionMirror [
  | env index |
  LispFunctionMirror class >> env: anEnv index: i [ ^self new setEnv: anEnv index: i ]
  setEnv: anEnv index: i [ env := anEnv. index := i ]
  environment [ ^env ]
  index [ ^index ]
  info [ ^env infoOf: index ]
  name [ ^self info at: 1 ]
  entry [ ^self info at: 2 ]
  end [ ^self info at: 3 ]
  size [ ^self end - self entry ]
  fileName [ ^self info at: 4 ]
  line [ ^self info at: 5 ]
  endLine [ ^self info at: 6 ]
  params [ ^self info at: 7 ]
  locals [ ^self info at: 8 ]
  inlinedNames [ ^self info at: 9 ]
  foldedNames [ ^self info at: 10 ]
  isMain [ ^index = 0 ]
  "dernière définition de ce nom (une fonction redéfinie garde ses anciennes versions)"
  isCurrent [ ^(env functionNamed: self name) = self ]
  "remplace la fonction par une nouvelle définition (source complète, à la place de l'ancienne
   dans son fichier : même source, même première ligne) ; rend son miroir"
  compile: aSource [
    self isMain ifTrue: [^LispError new signal: 'main cannot be redefined'].
    env load: aSource named: self fileName line: self line.
    ^env functionNamed: self name
  ]
  "traces"
  trace [ ^env trace: self name verbose: false ]
  traceVerbose [ ^env trace: self name verbose: true ]
  untrace [ ^env untrace: self name ]
  traceCount [ ^env traceCountOf: self name ]
  isTraced [ ^self traceCount notNil ]
  resetTrace [ ^env resetTrace: self name ]
  location [ self isMain ifTrue: [^'(niveau principal)']. ^self fileName , ':' , self line printString ]
  "source (nil pour main), désassemblage (même texte que lisp --disasm)"
  source [ ^env sourceOf: index ]
  disassembly [ ^env disassemblyOf: index ]
  inlined [ ^self inlinedNames collect: [:n | env functionNamed: n] ]
  folded [ ^self foldedNames collect: [:n | env globalNamed: n] ]
  "fonctions qui appellent celle-ci (Call), qu'elle appelle, qui prennent son adresse"
  callers [ ^env callersOf: index ]
  callees [ ^env calleesOf: index ]
  referencers [ ^env referencersOf: index ]
  "fonctions dont le code contient une copie de celle-ci (inlining)"
  inlinedInto [ | n | n := self name. ^(env functions select: [:f | f inlinedNames includes: n]) asArray ]
  = other [ ^(other isKindOf: LispFunctionMirror) and: [other index = index and: [other environment == env]] ]
  hash [ ^index hash ]
  printOn: aStream [ aStream nextPutAll: self name; nextPutAll: ' ('; nextPutAll: self location; nextPutAll: ')' ]
  summary [
    | s |
    s := WriteStream on: String new.
    s nextPutAll: self name; nextPutAll: ' · '; nextPutAll: self location.
    s nextPutAll: ' · ('; nextPutAll: (self params inject: '' into: [:a :p | a isEmpty ifTrue: [p] ifFalse: [a , ' ' , p]]); nextPutAll: ')'.
    s nextPutAll: ' · '; print: self locals size; nextPutAll: ' locaux · '; print: self size; nextPutAll: ' instructions'.
    self inlinedNames isEmpty ifFalse: [s nextPutAll: ' · inline '; print: self inlinedNames size].
    ^s contents
  ]
]

Object subclass: LispGlobalMirror [
  | env index |
  LispGlobalMirror class >> env: anEnv index: i [ ^self new setEnv: anEnv index: i ]
  setEnv: anEnv index: i [ env := anEnv. index := i ]
  environment [ ^env ]
  index [ ^index ]
  info [ ^env globalInfoOf: index ]
  name [ ^self info at: 1 ]
  address [ ^self info at: 2 ]
  "liaison d'un let du niveau principal ; lue comme une constante par une partie du code"
  isHidden [ ^self info at: 3 ]
  isFolded [ ^self info at: 4 ]
  "valeur actuelle (mot : SmallInteger, ou son écriture décimale s'il ne tient pas)"
  value [ ^env globalValueOf: index ]
  "objet Smalltalk désigné par la valeur, ou nil"
  object [ ^env objectAt: self value ]
  = other [ ^(other isKindOf: LispGlobalMirror) and: [other index = index and: [other environment == env]] ]
  hash [ ^index hash ]
  printOn: aStream [ aStream nextPutAll: self name; nextPutAll: ' = '; print: self value ]
]

Object subclass: LispFieldMirror [
  | name offset type isStruct |
  LispFieldMirror class >> from: anArray [ ^self new setFrom: anArray ]
  setFrom: a [ name := a at: 1. offset := a at: 2. type := a at: 3. isStruct := a at: 4 ]
  name [ ^name ]
  offset [ ^offset ]
  "i8 u8 i16 u16 i32 u32 i64, ou le nom de la structure incluse"
  type [ ^type ]
  isStruct [ ^isStruct ]
  printOn: aStream [ aStream nextPutAll: name; nextPutAll: ' '; nextPutAll: type; nextPutAll: ' @'; print: offset ]
]

Object subclass: LispStructMirror [
  | env index |
  LispStructMirror class >> env: anEnv index: i [ ^self new setEnv: anEnv index: i ]
  setEnv: anEnv index: i [ env := anEnv. index := i ]
  environment [ ^env ]
  index [ ^index ]
  info [ ^env structInfoOf: index ]
  name [ ^self info at: 1 ]
  size [ ^self info at: 2 ]
  align [ ^self info at: 3 ]
  fileName [ ^self info at: 4 ]
  line [ ^self info at: 5 ]
  location [ ^self fileName , ':' , self line printString ]
  fields [ ^(self info at: 6) collect: [:a | LispFieldMirror from: a] ]
  fieldNames [ ^self fields collect: [:f | f name] ]
  "texte de la structure à cette adresse (nil hors de la zone du Lisp)"
  describe: anAddress [ ^env describe: anAddress as: self name ]
  definitionString [
    | s |
    s := WriteStream on: String new.
    s nextPutAll: '(struct '; nextPutAll: self name.
    self fields do: [:f | s nextPutAll: ' ('; nextPutAll: f name; nextPutAll: ' '; nextPutAll: f type; nextPutAll: ')'].
    s nextPutAll: ')'; nl.
    s nextPutAll: '; '; print: self size; nextPutAll: ' octets, alignement '; print: self align; nextPutAll: ', '; nextPutAll: self location; nl.
    self fields do: [:f | s nextPutAll: ';   '; nextPutAll: f name; nextPutAll: ' @ '; print: f offset; nl].
    ^s contents
  ]
  = other [ ^(other isKindOf: LispStructMirror) and: [other index = index and: [other environment == env]] ]
  hash [ ^index hash ]
  printOn: aStream [ aStream nextPutAll: 'struct '; nextPutAll: self name ]
]

Object subclass: LispFrameMirror [
  | env data |
  LispFrameMirror class >> env: anEnv data: anArray [ ^self new setEnv: anEnv data: anArray ]
  setEnv: anEnv data: anArray [ env := anEnv. data := anArray ]
  "fonction (nil si inconnue), adresse de l'instruction en cours, source et ligne"
  function [ ^(data at: 1) < 0 ifTrue: [nil] ifFalse: [env function: (data at: 1)] ]
  ip [ ^data at: 2 ]
  fileName [ ^data at: 3 ]
  line [ ^data at: 4 ]
  "paramètres puis locaux : Associations nom -> valeur (nil : case pas encore réservée)"
  variables [ ^(data at: 5) collect: [:v | (v at: 1) -> (v at: 2)] ]
  valueOf: aName [ | vs | vs := data at: 5. 1 to: vs size do: [:i | ((vs at: i) at: 1) = aName ifTrue: [^(vs at: i) at: 2]]. ^nil ]
  printOn: aStream [
    | f |
    f := self function.
    f isNil ifTrue: [aStream print: self ip] ifFalse: [aStream nextPutAll: f name; nextPutAll: '+'; print: self ip - f entry].
    self fileName isNil ifFalse: [aStream nextPutAll: ' ('; nextPutAll: self fileName; nextPutAll: ':'; print: self line; nextPutAll: ')'].
    (data at: 5) do: [:v | aStream nextPutAll: ' '; nextPutAll: (v at: 1); nextPutAll: '='.
      (v at: 2) isNil ifTrue: [aStream nextPutAll: '?'] ifFalse: [aStream nextPutAll: (v at: 2) printString]]
  ]
]

Eval [ Smalltalk at: #Lisp put: LispEnvironment runtime ]

"--- outil du bureau : sources | fonctions (ou globales, structures, résultats) | texte"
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
  LispBrowser class >> appDescription [ ^'fonctions, globales et structures du runtime Lisp ; édition à chaud, traces' ]
  LispBrowser class >> appCategory [ ^'Développement' ]
  LispBrowser class >> defineActions: a [
    | act browsing |
    super defineActions: a.
    browsing := [:b | b isEditing not].
    act := [:n :l :cat :blk | ((a name: n label: l do: blk) category: cat; yourself) enabled: browsing; yourself].
    act value: #toggleDisassembly value: 'Source / désassemblage' value: 'Fonction' value: [:b | b toggleDisassembly].
    (a name: #accept label: 'Compiler la source' do: [:b | b accept]) category: 'Fonction'.
    act value: #toggleTrace value: 'Tracer / ne plus tracer' value: 'Fonction' value: [:b | b toggleTrace].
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
    #(#('Ctrl-S' #accept) #('d' #toggleDisassembly) #('t' #toggleTrace) #('c' #callers) #('e' #callees) #('r' #referencers)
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
    text readOnly: self isEditable not.
    desktop invalidate
  ]
  "source d'une fonction (pas main) : modifiable, Ctrl-S la compile et l'installe"
  isEditable [ ^(current isKindOf: LispFunctionMirror) and: [disasm not and: [current isMain not]] ]
  isEditing [ ^self isEditable and: [window focusView == text] ]
  accept [
    | m i err |
    self isEditable ifFalse: [^desktop message: 'Rien à compiler (source d''une fonction)'].
    m := [current compile: text text] on: LispError do: [:e | err := e messageText. nil].
    err isNil ifFalse: [^desktop message: 'Erreur : ' , err].
    m isNil ifTrue: [^desktop message: 'Compilée, mais la fonction ' , current name , ' a disparu'].
    i := list items indexOf: current.
    i > 0 ifTrue: [list items at: i put: m. list items: list items. list selection: i].
    self show: m.
    desktop message: 'Compilée : ' , m name
  ]
  toggleTrace [
    | f |
    (current isKindOf: LispFunctionMirror) ifFalse: [^desktop message: 'Choisir une fonction'].
    f := current.
    f isTraced
      ifTrue: [f untrace. desktop message: 'Trace arrêtée : ' , f name]
      ifFalse: [[f trace. desktop message: 'Tracée : ' , f name] on: LispError do: [:e | desktop message: 'Erreur : ' , e messageText]].
    current := env functionNamed: f name.
    self show: current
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
      ^current summary , (disasm ifTrue: [' · désassemblage'] ifFalse: [''])
        , (current traceCount ifNil: [''] ifNotNil: [:n | ' · tracée : ' , n printString , ' appels'])].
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
t tracer / ne plus tracer (appels comptés, dans la ligne d''état)
/ aller à une fonction    p pile Lisp    Retour arrière : liste précédente
Entrée : inspecter (une globale : l''objet qu''elle désigne)
Source d''une fonction : modifiable ; Ctrl-S la compile et l''installe (ses dépendants
sont recompilés ; noté dans le journal en session interactive)'
  ]
  menuEntries [ ^self contextMenuEntries ]
]

Eval [ Application register: LispBrowser ]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Application Array ChangeLog Changes Character Dictionary Error Inspector ListView Object
  ResultViewer Smalltalk SplitView String TextView ToolEval View WriteStream"
