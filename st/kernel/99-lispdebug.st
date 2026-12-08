"Débogueur Lisp (plan du Lisp vivant, étape 7). Un programme Lisp débogué tourne soit dans une VM
 imbriquée dans celle-ci (LispLocalDebuggee : prims 247-249, comme un conteneur : mémoire et code
 à lui, rien de partagé), soit dans un autre processus (LispRemoteDebuggee : `lisp
 --debug-server fichier`, LispExecutable). Même protocole (src/lang/debugger.rs) : step next finish
 continue stepi restart break clear breaks bt locals print list state budget. Le programme est
 compilé sans inlining et arrêté à sa première instruction. LispDebugger : fenêtre du bureau
 (source avec la ligne en cours, pile, variables, sortie). Refusé dans un conteneur."

Object subclass: LispDebuggee [
  | reason where output closed |
  init [ output := OrderedCollection new. closed := false ]
  "réponse brute à une commande : lignes (à définir)"
  send: aString [ ^self subclassResponsibility ]
  close [ closed := true ]
  isClosed [ ^closed ]
  tab [ ^Character value: 9 ]
  "champs d'une ligne séparés par des tabulations"
  fields: aLine [ ^(aLine splitOn: self tab) asArray ]
  "état, position et sortie notés depuis une réponse"
  absorb: lines [
    lines do: [:l |
      (l startsWith: 'state ') ifTrue: [reason := l copyFrom: 7 to: l size. where := nil].
      (l startsWith: 'at ') ifTrue: [where := self fields: (l copyFrom: 4 to: l size)].
      (l startsWith: '> ') ifTrue: [output add: (l copyFrom: 3 to: l size)].
      l = '>' ifTrue: [output add: '']].
    ^lines
  ]
  command: aString [
    closed ifTrue: [^LispError new signal: 'debug session closed'].
    ^self absorb: (self send: aString)
  ]
  "première ligne d'erreur d'une réponse (LispError), sinon la réponse"
  checked: lines [
    1 to: lines size do: [:i | | l |
      l := lines at: i.
      (l startsWith: 'error ') ifTrue: [^LispError new signal: (l copyFrom: 7 to: l size)]].
    ^lines
  ]

  "--- état : raison du dernier arrêt (start ready step break finish halt budget error …)"
  reason [ ^reason ]
  isHalted [ ^reason = 'halt' ]
  isError [ ^reason notNil and: [reason startsWith: 'error'] ]
  errorMessage [ ^self isError ifTrue: [reason copyFrom: 7 to: reason size] ifFalse: [nil] ]
  isStopped [ ^self isHalted not and: [self isError not] ]
  field: i [ | v | (where isNil or: [i > where size]) ifTrue: [^nil]. v := where at: i. ^v = '-' ifTrue: [nil] ifFalse: [v] ]
  ip [ ^(self field: 1) ifNotNil: [:v | v asNumber] ]
  functionName [ ^self field: 2 ]
  fileName [ ^self field: 3 ]
  line [ ^(self field: 4) ifNotNil: [:v | v asNumber] ]
  "sortie du programme depuis l'ouverture (une ligne par élément)"
  output [ ^output ]

  "--- exécution"
  step [ ^self command: 'step' ]
  next [ ^self command: 'next' ]
  finish [ ^self command: 'finish' ]
  continue [ ^self command: 'continue' ]
  stepi [ ^self command: 'stepi' ]
  restart [ output := OrderedCollection new. ^self command: 'restart' ]
  budget: n [ ^self checked: (self command: 'budget ' , n printString) ]

  "--- points d'arrêt : `source:ligne` ou nom de fonction"
  break: aSpec [ self checked: (self command: 'break ' , aSpec). ^true ]
  clear: aSpec [ self checked: (self command: 'clear ' , aSpec). ^true ]
  clearAll [ self command: 'clear'. ^true ]
  breakpoints [
    ^((self command: 'breaks') select: [:l | l startsWith: 'breakpoint ']) asArray
      collect: [:l | (self fields: (l copyFrom: 12 to: l size)) first]
  ]

  "--- inspection"
  "textes des cadres, du plus interne au plus externe"
  backtrace [
    ^((self command: 'bt') select: [:l | l startsWith: 'frame ']) asArray
      collect: [:l | (self fields: l) at: 2]
  ]
  "variables du cadre n : Associations nom -> texte de la valeur (`?` : pas encore réservée)"
  locals: n [
    ^((self command: 'locals ' , n printString) select: [:l | l startsWith: 'var ']) asArray
      collect: [:l | | f | f := self fields: (l copyFrom: 5 to: l size). (f at: 1) -> (f at: 2)]
  ]
  "valeur d'une variable du cadre le plus interne, sinon d'une globale (texte), ou nil"
  print: aName [
    | r |
    r := self command: 'print ' , aName.
    ^(r first startsWith: 'value ') ifTrue: [r first copyFrom: 7 to: r first size] ifFalse: [nil]
  ]
  "source de la fonction en cours : #(numéro marque texte) par ligne (marque '=>' en cours, '*' arrêt)"
  listing [
    ^((self command: 'list') select: [:l | l startsWith: 'line ']) asArray
      collect: [:l | | f | f := self fields: (l copyFrom: 6 to: l size). {(f at: 1) asNumber. f at: 2. f size >= 3 ifTrue: [f at: 3] ifFalse: ['']}]
  ]
  printOn: aStream [ aStream nextPutAll: 'a LispDebuggee ('; nextPutAll: (reason ifNil: ['?']); nextPutAll: ')' ]
]

LispDebuggee subclass: LispLocalDebuggee [
  | id |
  LispLocalDebuggee class >> primOpen: aSource name: aName heap: h stack: s [
    <primitive: #lispLocalDebuggeeOpenNameHeap>
    ^LispError new signal: 'Lisp debugger unavailable'
  ]
  LispLocalDebuggee class >> primCommand: n text: aString [ <primitive: #lispLocalDebuggeeCommandText> ^nil ]
  LispLocalDebuggee class >> primClose: n [ <primitive: #lispLocalDebuggeeClose> ^false ]
  "programme Lisp (source complète, prélude compris) dans une VM imbriquée"
  LispLocalDebuggee class >> open: aSource named: aName [ ^self new setSource: aSource name: aName ]
  setSource: aSource name: aName [
    | r |
    self init.
    r := self class primOpen: aSource name: aName heap: 1048576 stack: 1048576.
    r isString ifTrue: [^LispError new signal: r].
    id := r.
    self command: 'state'
  ]
  id [ ^id ]
  send: aString [
    | r |
    r := self class primCommand: id text: aString.
    r isNil ifTrue: [closed := true. ^LispError new signal: 'debug session closed'].
    ^r splitLines
  ]
  close [ closed ifFalse: [self class primClose: id. closed := true] ]
]

LispDebuggee subclass: LispRemoteDebuggee [
  | job path |
  "programme Lisp d'un fichier dans un autre processus (`lisp --debug-server`)"
  LispRemoteDebuggee class >> openFile: aPath [ ^self new setFile: aPath ]
  setFile: aPath [
    self init.
    path := Fs absolute: aPath.
    (Smalltalk at: #LispExecutable ifAbsent: [nil]) isNil ifTrue: [^LispError new signal: 'lisp program not found (LispExecutable)'].
    job := Job open: {Smalltalk at: #LispExecutable. '--debug-server'. path}.
    self absorb: self readReply
  ]
  path [ ^path ]
  job [ ^job ]
  readReply [
    | lines l |
    lines := OrderedCollection new.
    [l := job nextLine. l isNil or: [l = '@end']] whileFalse: [lines add: l].
    l isNil ifTrue: [
      closed := true.
      job wait.
      ^LispError new signal: (job errorOutput isEmpty ifTrue: ['debugger process ended'] ifFalse: [job errorOutput trimSeparators])].
    ^lines asArray
  ]
  send: aString [
    job write: aString , (String with: (Character value: 10)).
    ^self readReply
  ]
  close [
    closed ifFalse: [
      closed := true.
      [job write: 'quit' , (String with: (Character value: 10)). job closeInput] on: Error do: [:e | nil].
      job wait: 2000.
      job kill]
  ]
]

LispEnvironment extend [
  "débogueur : programme dans une VM imbriquée (source), ou dans un autre processus (fichier)"
  debug: aSource named: aName [ ^LispLocalDebuggee open: aSource named: aName ]
  debugFile: aPath [ ^LispLocalDebuggee open: (Fs read: aPath) named: (Fs absolute: aPath) ]
  debugRemote: aPath [ ^LispRemoteDebuggee openFile: aPath ]
]

"--- fenêtre du débogueur : source (ligne en cours sélectionnée) | pile, variables ; sortie ; état"
View subclass: LispDebuggerStatus [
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

Application subclass: LispDebugger [
  | debuggee window source frames vars output status rows session |
  LispDebugger class >> openIn: aDesktop on: aDebuggee title: aString [ ^self runNew: [:app | app openIn: aDesktop on: aDebuggee title: aString] in: aDesktop ]
  "fenêtre d'une session gardée (LispSession) : la fermer ne ferme pas la session"
  LispDebugger class >> openIn: aDesktop session: aSession [
    ^self runNew: [:app | app setSession: aSession; openIn: aDesktop on: aSession debuggee title: 'Débogueur Lisp : ' , aSession name] in: aDesktop
  ]
  setSession: aSession [ session := aSession ]
  LispDebugger class >> appName [ ^'Débogueur Lisp' ]
  LispDebugger class >> appDescription [ ^'programme Lisp pas à pas : points d''arrêt, pile, variables' ]
  LispDebugger class >> appCategory [ ^'Développement' ]
  LispDebugger class >> defineActions: a [
    | act |
    super defineActions: a.
    act := [:n :l :cat :blk | (a name: n label: l do: blk) category: cat; yourself].
    #(#(#step 'Step') #(#next 'Next') #(#finish 'Finish') #(#continue 'Continue') #(#stepi 'Stepi')) do: [:p |
      act value: (p at: 1) value: (p at: 2) value: 'Exécution' value: [:t | t do: (p at: 1) asString]].
    act value: #restart value: 'Redémarrer' value: 'Exécution' value: [:t | t restartProgram].
    act value: #toggleBreak value: 'Point d''arrêt sur la ligne' value: 'Points d''arrêt' value: [:t | t toggleBreak].
    act value: #breakAtFunction value: 'Point d''arrêt sur une fonction…' value: 'Points d''arrêt' value: [:t | t breakAtFunction].
    act value: #help value: 'Aide' value: 'Aide' value: [:t | t showHelp]
  ]
  LispDebugger class >> defineKeys: k [
    super defineKeys: k.
    #(#('s' #step) #('n' #next) #('f' #finish) #('c' #continue) #('i' #stepi) #('r' #restart) #('b' #toggleBreak)
      #('a' #breakAtFunction) #('?' #help)) do: [:p | k bind: (p at: 1) to: (p at: 2)]
  ]
  restartProgram [ debuggee restart. self refresh. desktop message: 'Redémarré' ]
  showHelp [ ResultViewer open: self helpText title: 'Aide' in: desktop ]
  session [ ^session ]
  openIn: aDesktop on: aDebuggee title: aString [
    self attachTo: aDesktop.
    debuggee := aDebuggee.
    rows := #().
    source := TextView new.
    source readOnly: true.
    frames := ListView new.
    frames displayBlock: [:f | f].
    frames onSelect: [:f | self showLocals].
    vars := ListView new.
    vars displayBlock: [:a | a key , ' = ' , a value].
    output := TextView new.
    output readOnly: true.
    status := LispDebuggerStatus new tool: self.
    window := self
      open: ((SplitView vertical: {
          (SplitView horizontal: {source. (SplitView vertical: {frames. vars}) weights: #(1 1); yourself}) weights: #(3 2); yourself.
          output.
          status}) weights: #(4 1 -1); yourself)
      title: aString.
    window menuBlock: [self menuEntries].
    window onClose: [:win | session isNil ifTrue: [debuggee close] ifFalse: [session windowClosed: self]].
    window focusView: source.
    self refresh.
    ^self
  ]
  debuggee [ ^debuggee ]
  window [ ^window ]
  source [ ^source ]
  frames [ ^frames ]
  vars [ ^vars ]
  output [ ^output ]
  "numéro de ligne source de chaque ligne du texte"
  rows [ ^rows ]
  statusText [
    | s |
    s := debuggee reason ifNil: ['?'].
    debuggee functionName isNil ifFalse: [s := s , ' · ' , debuggee functionName].
    debuggee fileName isNil ifFalse: [s := s , ' · ' , debuggee fileName , ':' , debuggee line printString].
    ^s , ' · s n f c i r b · ? aide'
  ]
  refresh [
    | list cur |
    list := debuggee isHalted ifTrue: [#()] ifFalse: [[debuggee listing] on: LispError do: [:e | #()]].
    rows := list collect: [:l | l at: 1].
    source text: (list isEmpty
      ifTrue: [debuggee isHalted ifTrue: ['; programme terminé'] ifFalse: ['; pas de source ici']]
      ifFalse: [(list collect: [:l | (self pad: (l at: 1)) , ' ' , (self markOf: (l at: 2)) , ' ' , (l at: 3)])
        inject: '' into: [:a :b | a isEmpty ifTrue: [b] ifFalse: [a , (String with: (Character value: 10)) , b]]]).
    cur := list detect: [:l | (l at: 2) = '=>'] ifNone: [nil].
    cur isNil ifFalse: [| r | r := (list indexOf: cur) - 1. source selectFrom: r col: 0 to: r col: (source lines at: r + 1) size].
    frames items: (debuggee isHalted ifTrue: [#()] ifFalse: [debuggee backtrace]).
    frames items isEmpty ifFalse: [frames selection: 1].
    self showLocals.
    output text: (debuggee output inject: '' into: [:a :b | a isEmpty ifTrue: [b] ifFalse: [a , (String with: (Character value: 10)) , b]]).
    desktop invalidate
  ]
  pad: n [ | s | s := n printString. ^(String new: (5 - s size max: 0) withAll: $ ) , s ]
  markOf: m [ ^m = '=>' ifTrue: ['=>'] ifFalse: [m = '*' ifTrue: [' *'] ifFalse: ['  ']] ]
  showLocals [
    | i |
    i := frames selection.
    vars items: ((i isNil or: [i = 0]) ifTrue: [#()] ifFalse: [debuggee locals: i - 1]).
    desktop invalidate
  ]
  do: aCommand [
    [debuggee command: aCommand] on: LispError do: [:e | desktop message: 'Erreur : ' , e messageText].
    self refresh.
    debuggee isError ifTrue: [desktop message: 'Erreur : ' , debuggee errorMessage].
    debuggee isHalted ifTrue: [desktop message: 'Programme terminé'].
    debuggee reason = 'budget' ifTrue: [desktop message: 'Budget d''instructions épuisé (c pour continuer)']
  ]
  "point d'arrêt sur la ligne du curseur dans la source"
  toggleBreak [
    | n spec |
    (rows isEmpty or: [debuggee fileName isNil]) ifTrue: [^desktop message: 'Pas de source ici'].
    n := rows at: (source row + 1 min: rows size).
    spec := debuggee fileName , ':' , n printString.
    [(debuggee breakpoints includes: spec)
        ifTrue: [debuggee clear: spec. desktop message: 'Point d''arrêt retiré : ' , spec]
        ifFalse: [debuggee break: spec. desktop message: 'Point d''arrêt : ' , spec]]
      on: LispError do: [:e | desktop message: 'Erreur : ' , e messageText].
    self refresh
  ]
  breakAtFunction [
    desktop prompt: 'Arrêt à la fonction :' initial: '' then: [:s |
      [debuggee break: s. desktop message: 'Point d''arrêt : ' , s] on: LispError do: [:e | desktop message: 'Erreur : ' , e messageText].
      self refresh]
  ]
  helpText [
    ^'Débogueur Lisp
s step : instruction suivante (entre dans les appels)    n next : sans y entrer
f finish : jusqu''au retour de la fonction    c continue : jusqu''à un point d''arrêt
i stepi : une instruction de la VM    r restart : depuis le début (points d''arrêt gardés)
b point d''arrêt sur la ligne du curseur (source)    a point d''arrêt sur une fonction
Pile : choisir un cadre montre ses variables. Fermer la fenêtre arrête le programme.'
  ]
  menuEntries [ ^self contextMenuEntries ]
]

LispEnvironment extend [
  "ouvre le débogueur du bureau sur un programme : source (VM imbriquée) ou fichier (autre processus)"
  debugIn: aDesktop source: aSource named: aName [ ^LispDebugger openIn: aDesktop on: (self debug: aSource named: aName) title: 'Débogueur Lisp : ' , aName ]
  debugIn: aDesktop file: aPath [ ^LispDebugger openIn: aDesktop on: (self debugFile: aPath) title: 'Débogueur Lisp : ' , aPath ]
  debugIn: aDesktop remote: aPath [ ^LispDebugger openIn: aDesktop on: (self debugRemote: aPath) title: 'Débogueur Lisp (processus) : ' , aPath ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Application Array Character Error Fs Job LispEnvironment LispError ListView Object
  OrderedCollection ResultViewer Smalltalk SplitView String TextView View"
