"Sessions de débogage Lisp de la session Smalltalk : LispSession (programme Lisp débogué dans une VM
 imbriquée — conteneur Lisp : mémoire et code à lui — ou dans un autre processus `lisp
 --debug-server`), registre `LispSession all`, et l'outil du bureau « Mise au point Lisp »
 (LispSessionsTool : liste des sessions avec leur état et leur position, nouvelle session depuis un
 fichier (VM imbriquée ou processus), depuis un texte (éditeur : « Déboguer ce fichier Lisp »),
 fenêtre du débogueur (LispDebugger : la fermer garde la session), redémarrer, fermer, oublier)."

Object subclass: LispSession [
  | name kind source path debuggee window |
  Sessions := nil.
  LispSession class >> all [ ^Sessions ifNil: [Sessions := OrderedCollection new] ]
  LispSession class >> register: aSession [ self all add: aSession. ^aSession ]
  "programme (source complète) dans une VM imbriquée"
  LispSession class >> source: aSource named: aName [ ^self register: (self new setKind: #local name: aName source: aSource path: nil) ]
  "fichier dans une VM imbriquée (lu maintenant) ou dans un autre processus"
  LispSession class >> file: aPath [ | p | p := Fs absolute: aPath. ^self register: (self new setKind: #local name: p source: (Fs read: p) path: p) ]
  LispSession class >> remote: aPath [ | p | p := Fs absolute: aPath. ^self register: (self new setKind: #remote name: p source: nil path: p) ]
  setKind: aSymbol name: aName source: aSource path: aPath [
    kind := aSymbol. name := aName. source := aSource. path := aPath.
    self open
  ]
  open [
    debuggee := kind == #local
      ifTrue: [LispLocalDebuggee open: source named: name]
      ifFalse: [LispRemoteDebuggee openFile: path]
  ]
  name [ ^name ]
  kind [ ^kind ]
  isRemote [ ^kind == #remote ]
  source [ ^source ]
  path [ ^path ]
  debuggee [ ^debuggee ]
  window [ ^window ]
  isClosed [ ^debuggee isClosed ]
  kindLabel [ ^kind == #local ifTrue: ['VM imbriquée'] ifFalse: ['processus'] ]
  stateLabel [
    | s |
    debuggee isClosed ifTrue: [^'fermée'].
    s := debuggee reason ifNil: ['?'].
    debuggee functionName isNil ifFalse: [s := s , ' · ' , debuggee functionName].
    debuggee line isNil ifFalse: [s := s , ':' , debuggee line printString].
    ^s
  ]
  label [ ^name , '  [' , self kindLabel , '] ' , self stateLabel ]
  printOn: aStream [ aStream nextPutAll: 'LispSession('; nextPutAll: name; nextPutAll: ')' ]
  "recommence depuis le début (points d'arrêt gardés) ; une session fermée est rouverte (un fichier
   d'une session imbriquée n'est pas relu : texte de l'ouverture)"
  restart [
    debuggee isClosed ifTrue: [self open] ifFalse: [debuggee restart].
    ^self
  ]
  close [ debuggee close ]
  forget [
    self close.
    LispSession all remove: self ifAbsent: [nil]
  ]
  windowOpened: aDebugger [ window := aDebugger ]
  windowClosed: aDebugger [ window == aDebugger ifTrue: [window := nil] ]
  infoText [
    | s nl |
    nl := String with: (Character value: 10).
    s := WriteStream on: String new.
    s nextPutAll: name; nextPutAll: nl; nextPutAll: self kindLabel; nextPutAll: ' · '; nextPutAll: self stateLabel.
    debuggee isClosed ifFalse: [
      debuggee fileName isNil ifFalse: [s nextPutAll: nl; nextPutAll: 'source : '; nextPutAll: debuggee fileName].
      s nextPutAll: nl; nextPutAll: 'points d''arrêt : '.
      ([debuggee breakpoints] on: LispError do: [:e | #()]) do: [:b | s nextPutAll: b; nextPutAll: ' ']].
    debuggee output isEmpty ifFalse: [
      s nextPutAll: nl; nextPutAll: nl; nextPutAll: 'sortie :'.
      debuggee output do: [:l | s nextPutAll: nl; nextPutAll: l]].
    ^s contents
  ]
]

"--- outil « Mise au point Lisp »"
View subclass: LispSessionsStatus [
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

Object subclass: LispSessionsTool [
  | desktop window list info status |
  LispSessionsTool class >> openIn: aDesktop [ ^aDesktop sync: [self new openIn: aDesktop] ]
  "nouvelle session sur un texte, fenêtre du débogueur ouverte (éditeur de texte)"
  LispSessionsTool class >> debugSource: aSource named: aName in: aDesktop [
    ^self openDebuggerOn: (LispSession source: aSource named: aName) in: aDesktop
  ]
  LispSessionsTool class >> openDebuggerOn: aSession in: aDesktop [
    | d |
    (aSession window notNil and: [aDesktop windows includes: aSession window window]) ifTrue: [
      aDesktop activate: aSession window window.
      ^aSession window].
    aSession isClosed ifTrue: [aSession restart].
    d := LispDebugger openIn: aDesktop session: aSession.
    aSession windowOpened: d.
    ^d
  ]
  openIn: aDesktop [
    desktop := aDesktop.
    list := ListView new.
    list displayBlock: [:s | s label].
    list onSelect: [:s | self showSession].
    list onOpen: [:s | self openDebugger].
    info := TextView new.
    info readOnly: true.
    status := LispSessionsStatus new tool: self.
    window := desktop
      open: ((SplitView vertical: {(SplitView horizontal: {list. info}) weights: #(1 1); yourself. status}) weights: #(1 -1); yourself)
      title: 'Mise au point Lisp'.
    window onKey: [:ev | self handleKey: ev].
    window menuBlock: [self menuEntries].
    window focusView: list.
    self refresh.
    ^self
  ]
  window [ ^window ]
  list [ ^list ]
  info [ ^info ]
  session [ ^list selectedItem ]
  refresh [
    | s |
    s := self session.
    list items: LispSession all asArray.
    (s notNil and: [LispSession all includes: s])
      ifTrue: [list selectItem: s]
      ifFalse: [list items isEmpty ifFalse: [list selection: list items size]].
    self showSession
  ]
  showSession [
    | s |
    s := self session.
    info text: (s isNil ifTrue: ['Aucune session : n (fichier, VM imbriquée) ou p (fichier, autre processus)'] ifFalse: [s infoText]).
    desktop invalidate
  ]
  statusText [ ^LispSession all size printString , ' session(s) · n fichier (VM imbriquée) · p processus · Entrée débogueur · r redémarrer · d fermer · x oublier · ? aide' ]
  needSession [
    self session isNil ifTrue: [desktop message: 'Choisir une session'. ^false].
    ^true
  ]
  newLocal [ desktop chooseFile: 'Fichier Lisp (VM imbriquée)' in: nil filter: '*.lisp' then: [:p | self open: p remote: false] ]
  newRemote [ desktop chooseFile: 'Fichier Lisp (autre processus)' in: nil filter: '*.lisp' then: [:p | self open: p remote: true] ]
  "nouvelle session sur un fichier ; nil si elle n'a pas pu s'ouvrir (message)"
  open: aPath remote: aBoolean [
    | s err |
    err := nil.
    s := [aBoolean ifTrue: [LispSession remote: aPath] ifFalse: [LispSession file: aPath]]
      on: Error do: [:e | err := e messageText. nil].
    err isNil ifFalse: [desktop message: 'Erreur : ' , err. ^nil].
    self refresh.
    list selectItem: s.
    self showSession.
    self class openDebuggerOn: s in: desktop.
    ^s
  ]
  openDebugger [ self needSession ifTrue: [self class openDebuggerOn: self session in: desktop] ]
  restart [
    | err |
    self needSession ifFalse: [^nil].
    err := nil.
    [self session restart] on: Error do: [:e | err := e messageText].
    self showSession.
    desktop message: (err isNil ifTrue: ['Redémarrée'] ifFalse: ['Erreur : ' , err])
  ]
  closeSession [ self needSession ifTrue: [self session close. self showSession. desktop message: 'Session fermée'] ]
  forget [ self needSession ifTrue: [self session forget. self refresh] ]
  helpText [
    ^'Mise au point Lisp : programmes Lisp débogués
n nouvelle session sur un fichier, dans une VM imbriquée (conteneur Lisp : mémoire et code à lui)
p nouvelle session sur un fichier, dans un autre processus (lisp --debug-server)
Entrée fenêtre du débogueur (la fermer garde la session) · r redémarrer (rouvre une session fermée)
d fermer la session · x l''oublier · g relire l''état
Depuis l''éditeur de texte : menu « Déboguer ce fichier Lisp » (texte de l''éditeur, VM imbriquée).'
  ]
  showHelp [ ResultViewer open: self helpText title: 'Aide : mise au point Lisp' in: desktop ]
  handleKey: ev [
    | c |
    window focusView == list ifFalse: [^false].
    (Key isPlain: ev) ifFalse: [^false].
    c := Key code: ev.
    c = $n value ifTrue: [self newLocal. ^true].
    c = $p value ifTrue: [self newRemote. ^true].
    c = $r value ifTrue: [self restart. ^true].
    c = $d value ifTrue: [self closeSession. ^true].
    c = $x value ifTrue: [self forget. ^true].
    c = $g value ifTrue: [self refresh. ^true].
    c = $? value ifTrue: [self showHelp. ^true].
    ^false
  ]
  menuEntries [
    ^{'Nouvelle session (VM imbriquée)… (n)' -> [self newLocal].
      'Nouvelle session (processus)… (p)' -> [self newRemote].
      'Débogueur (Entrée)' -> [self openDebugger].
      'Redémarrer (r)' -> [self restart].
      'Fermer la session (d)' -> [self closeSession].
      'Oublier la session (x)' -> [self forget].
      'Relire (g)' -> [self refresh].
      'Aide (?)' -> [self showHelp]}
  ]
]

TextEditor extend [
  "débogue le texte de l'éditeur (programme Lisp) dans une VM imbriquée"
  debugLisp [
    | err |
    err := nil.
    [LispSessionsTool debugSource: view text named: self pathString in: desktop] on: Error do: [:e | err := e messageText].
    err isNil ifFalse: [desktop message: 'Erreur : ' , err]
  ]
]

Eval [
  Desktop registerTool: 'Mise au point Lisp' action: [:d | LispSessionsTool openIn: d]
]
