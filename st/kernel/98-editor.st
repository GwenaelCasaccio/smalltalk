"Éditeur de texte du bureau (TextEditor). Raccourcis classiques : Ctrl-N nouveau, Ctrl-O ouvrir,
 Ctrl-S enregistrer, F12 enregistrer sous, Ctrl-A tout sélectionner (Origine = début de ligne),
 Ctrl-C/X/V presse-papiers. Titre = nom du fichier (* si modifié), ligne d'état en bas de la
 fenêtre ; fermer une fenêtre modifiée ou quitter le bureau demande confirmation. Depuis un shell du
 bureau : `edit` (document vide) ou `edit file: 'notes.txt'` (créé à l'enregistrement s'il n'existe
 pas)."

"zone d'édition : TextView avec Ctrl-A = tout sélectionner"
TextView subclass: EditorView [
  handleKey: ev [
    ((Key ctrl: ev) and: [(Key code: ev) = 97]) ifTrue: [self selectAll. ^true].
    ^super handleKey: ev
  ]
]

"ligne d'état de l'éditeur (en bas de sa fenêtre)"
View subclass: EditorStatus [
  | editor |
  editor: aTextEditor [ editor := aTextEditor ]
  canFocus [ ^false ]
  drawOn: c [
    | t v right |
    t := self theme.
    v := editor view.
    c fill: c bounds attr: t status.
    right := 'ligne ' , (v row + 1) printString , ', col ' , (v cursorColumn + 1) printString ,
      ' · ' , v lineCount printString , ' lignes' , (editor isModified ifTrue: [' · modifié'] ifFalse: ['']).
    c text: ' ' , editor pathString x: 0 y: 0 width: (c width - (Utf8 columnsOf: right) - 1 max: 0) attr: t status.
    c text: right x: (c width - (Utf8 columnsOf: right) max: 0) y: 0 attr: t status
  ]
]

Object subclass: TextEditor [
  | desktop window view status path savedVersion |
  TextEditor class >> openIn: aDesktop [ ^aDesktop sync: [self new openIn: aDesktop] ]
  "chemin relatif au répertoire courant du processus appelant (un shell)"
  TextEditor class >> openIn: aDesktop file: aPath [
    | p |
    p := Fs absolute: aPath.
    ^aDesktop sync: [(self new openIn: aDesktop) loadFile: p; yourself]
  ]
  openIn: aDesktop [
    | split |
    desktop := aDesktop.
    view := EditorView new.
    view onChange: [:v | self updateTitle].
    status := EditorStatus new editor: self.
    split := SplitView vertical: (Array with: view with: status).
    split weights: #(1 -1).
    window := desktop open: split title: 'Sans titre'.
    window onKey: [:ev | self handleKey: ev].
    window menuBlock: [self menuEntries].
    window closeGuard: [:close | self confirmDiscardThen: close].
    window dirtyBlock: [self isModified].
    window focusView: view.
    savedVersion := view version.
    ^self
  ]
  window [ ^window ]
  view [ ^view ]
  path [ ^path ]
  isModified [ ^view version ~= savedVersion ]
  isSilentResult [ ^true ]
  name [
    | i |
    path isNil ifTrue: [^'Sans titre'].
    i := path size.
    [i > 0 and: [(path at: i) ~= $/]] whileTrue: [i := i - 1].
    ^path copyFrom: i + 1 to: path size
  ]
  pathString [ ^path isNil ifTrue: ['Sans titre'] ifFalse: [path] ]
  updateTitle [ window title: self name , (self isModified ifTrue: [' *'] ifFalse: ['']) ]
  menuEntries [
    ^{'Nouveau (Ctrl-N)' -> [self newWindow].
      'Ouvrir… (Ctrl-O)' -> [self open].
      'Enregistrer (Ctrl-S)' -> [self save].
      'Enregistrer sous… (F12)' -> [self saveAs].
      'Fermer (F4)' -> [desktop close: window]}
  ]
  handleKey: ev [
    | c |
    c := Key code: ev.
    (Key ctrl: ev) ifTrue: [
      c = 110 ifTrue: [self newWindow. ^true].
      c = 111 ifTrue: [self open. ^true].
      c = 115 ifTrue: [self save. ^true]].
    c = (Key function: 12) ifTrue: [self saveAs. ^true].
    ^false
  ]

  "--- fichiers"
  "charge le fichier p (absolu) ; un fichier absent donne un document vide qui sera créé"
  loadFile: p [
    | text failed |
    failed := false.
    (Fs exists: p)
      ifTrue: [
        text := [Fs read: p] on: FileError do: [:e | desktop message: 'Erreur : ' , e messageText. failed := true. nil].
        failed ifTrue: [^self].
        view text: text]
      ifFalse: [view text: ''. desktop message: 'Nouveau fichier : ' , p].
    path := p.
    savedVersion := view version.
    self updateTitle
  ]
  "enregistre dans p ; vrai si réussi"
  writeTo: p [
    | failed |
    failed := false.
    [Fs write: p with: view text] on: FileError do: [:e | desktop message: 'Erreur : ' , e messageText. failed := true].
    failed ifTrue: [^false].
    "le mot en cours est fermé : annuler la frappe qui suit ramène exactement à l'état enregistré"
    view closeUndoGroup.
    path := p.
    savedVersion := view version.
    self updateTitle.
    desktop message: 'Enregistré : ' , p.
    ^true
  ]
  save [ self saveThen: [] ]
  "enregistre (en demandant le nom s'il n'y en a pas encore), puis aBlock si réussi"
  saveThen: aBlock [
    path isNil ifTrue: [^self saveAsThen: aBlock].
    (self writeTo: path) ifTrue: [aBlock value]
  ]
  saveAs [ self saveAsThen: [] ]
  saveAsThen: aBlock [
    desktop prompt: 'Enregistrer sous :' initial: (path ifNil: ['']) then: [:p |
      (p notEmpty and: [self writeTo: (Fs absolute: p)]) ifTrue: [aBlock value]]
  ]
  open [
    self confirmDiscardThen: [
      desktop prompt: 'Ouvrir :' initial: '' then: [:p | p isEmpty ifFalse: [self loadFile: (Fs absolute: p)]]]
  ]
  newWindow [ TextEditor openIn: desktop ]
  "s'il y a des modifications : enregistrer (o) ou les abandonner (n), puis aBlock ; Échap annule"
  confirmDiscardThen: aBlock [
    self isModified ifFalse: [^aBlock value].
    desktop confirm: 'Enregistrer les modifications de ' , self name , ' ?' then: [:ok |
      ok ifTrue: [self saveThen: aBlock] ifFalse: [aBlock value]]
  ]
]

"commande des shells du bureau"
Command subclass: Edit [
  helpText [ ^'edit                 open an empty text editor (desktop)
  edit file: path     edit a file (created when saved if it does not exist)' ]
  desktop [ ^Desktop current ifNil: [RunError signal: 'edit: no desktop (st -i --gui)'] ]
  value [ ^TextEditor openIn: self desktop ]
  file: aPath [ ^TextEditor openIn: self desktop file: aPath ]
  printOn: aStream [ aStream nextPutAll: 'edit' ]
]

Eval [
  Smalltalk at: 'edit' put: Edit new.
  Desktop registerTool: 'Editeur de texte' action: [:d | TextEditor openIn: d]
]
