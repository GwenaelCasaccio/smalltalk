"Éditeur de texte du bureau (TextEditor). Raccourcis classiques : Alt-N nouveau, Ctrl-O ouvrir,
 Ctrl-S enregistrer, F12 enregistrer sous, Ctrl-A tout sélectionner (Origine = début de ligne),
 Ctrl-C/X/V presse-papiers, Ctrl-Z/Ctrl-Y annuler/rétablir (par mot), Ctrl-F rechercher (barre en
 haut de la fenêtre, InputBar : recherche à chaque frappe, Entrée ou Ctrl-G suivant, Échap ferme),
 Ctrl-G suivant, Ctrl-R remplacer dans tout le texte (o/n/t), Ctrl-L aller à la ligne (même barre). Entrée reprend l'indentation de la
 ligne ; numéros de ligne (marge à gauche) par le menu de la fenêtre. Titre = nom du fichier (* si modifié), ligne d'état en bas de la
 fenêtre ; fermer une fenêtre modifiée ou quitter le bureau demande confirmation. Depuis un shell du
 bureau : `edit` (document vide) ou `edit file: 'notes.txt'` (créé à l'enregistrement s'il n'existe
 pas). Un fichier de plus de bigFileThreshold octets (1 Mo) reste sur le disque (PieceTable : lu à
 la demande, enregistré par morceaux puis renommé ; refusé s'il a changé sur le disque)."

"zone d'édition : TextView avec Ctrl-A = tout sélectionner, Entrée = indentation automatique"
TextView subclass: EditorView [
  handleKey: ev [
    ((Key ctrl: ev) and: [(Key code: ev) = 97]) ifTrue: [self selectAll. ^true].
    (ev = Key enter and: [readOnly not]) ifTrue: [self newlineIndented. ^true].
    ^super handleKey: ev
  ]
  "saut de ligne suivi des blancs de tête (espaces, tabulations) de la ligne où il est inséré,
   sans dépasser le curseur (début de la sélection s'il y en a une)"
  newlineIndented [
    | r c line i |
    self hasSelection
      ifTrue: [r := self selectionRange. c := r at: 2. r := r at: 1]
      ifFalse: [r := row. c := col].
    line := self lineAt: r.
    i := 0.
    [i < c and: [(line at: i + 1) value = 32 or: [(line at: i + 1) value = 9]]] whileTrue: [i := i + 1].
    self insert: (String with: (Character value: 10)) , (line copyFrom: 1 to: i)
  ]
]

"marge des numéros de ligne, synchronisée sur le défilement de la zone d'édition"
View subclass: LineNumbers [
  | view |
  view: anEditorView [ view := anEditorView ]
  canFocus [ ^false ]
  "largeur voulue : chiffres du nombre de lignes + une espace"
  preferredWidth [ ^(view lineCount printString size max: 2) + 1 ]
  drawOn: c [
    | t n s |
    t := self theme.
    c fill: c bounds attr: t normal.
    0 to: c height - 1 do: [:y |
      n := view top + y.
      n < view lineCount ifTrue: [
        s := (n + 1) printString.
        c text: s x: (c width - 1 - s size max: 0) y: y attr: (n = view row ifTrue: [t normal] ifFalse: [t dim])]]
  ]
]

"ligne d'état de l'éditeur (en bas de sa fenêtre)"
View subclass: EditorStatus [
  | editor |
  editor: aTextEditor [ editor := aTextEditor ]
  canFocus [ ^false ]
  drawOn: c [
    | t v right w ws |
    t := self theme.
    v := editor view.
    c fill: c bounds attr: t status.
    "redessinée à chaque frappe : un flux plutôt qu'une suite de concaténations"
    ws := WriteStream on: (String new: 64).
    v caretCount > 1 ifTrue: [ws print: v caretCount; nextPutAll: ' curseurs · '].
    ws nextPutAll: 'ligne '; print: v row + 1; nextPutAll: ', col '; print: v cursorColumn + 1;
      nextPutAll: ' · '; print: v lineCount; nextPutAll: ' lignes'.
    editor isBigFile ifTrue: [ws nextPutAll: ' · lu à la demande'].
    editor isModified ifTrue: [ws nextPutAll: ' · modifié'].
    right := ws contents.
    w := Utf8 columnsOf: right.
    c text: ' ' , editor pathString x: 0 y: 0 width: (c width - w - 1 max: 0) attr: t status.
    c text: right x: (c width - w max: 0) y: 0 attr: t status
  ]
]

Application subclass: TextEditor [
  | window view status path savedVersion lastSearch lastReplace split gutter body frame findBar barMode findOrigin textName diskStamp |
  BigFile := 1048576.
  TextEditor class >> openIn: aDesktop [ ^self runNew: [:app | app openIn: aDesktop] in: aDesktop ]
  "the file manager opens text files here (Application class >> opensDocument:)"
  TextEditor class >> opensDocument: aPath [ ^[(FileEntry path: aPath) looksLikeText] on: Error do: [:e | e return: false] ]
  TextEditor class >> appName [ ^'Editeur de texte' ]
  TextEditor class >> appDescription [ ^'éditer des fichiers texte (gros fichiers lus à la demande)' ]
  TextEditor class >> appCategory [ ^'Édition' ]
  TextEditor class >> defineActions: a [
    super defineActions: a.
    (a name: #newDocument label: 'Nouveau' do: [:e | e newWindow]) category: 'Fichier'.
    (a name: #openFile label: 'Ouvrir…' do: [:e | e open]) category: 'Fichier'.
    (a name: #save label: 'Enregistrer' do: [:e | e save]) category: 'Fichier'.
    (a name: #saveAs label: 'Enregistrer sous…' do: [:e | e saveAs]) category: 'Fichier'.
    (a name: #undo label: 'Annuler' do: [:e | e view undo]) category: 'Édition'; shortcutText: 'Ctrl-Z'.
    (a name: #redo label: 'Rétablir' do: [:e | e view redo]) category: 'Édition'; shortcutText: 'Ctrl-Y'.
    (a name: #find label: 'Rechercher…' do: [:e | e find]) category: 'Édition'.
    (a name: #findAgain label: 'Suivant' do: [:e | e findAgain]) category: 'Édition'.
    (a name: #replace label: 'Remplacer…' do: [:e | e replace]) category: 'Édition'.
    (a name: #goToLine label: 'Aller à la ligne…' do: [:e | e goToLine]) category: 'Édition'.
    ((a name: #nextOccurrence label: 'Occurrence suivante' do: [:e | e view selectNextOccurrence])
      category: 'Édition'; yourself) enabled: [:e | e window focusView == e view].
    ((a name: #selectAllFound label: 'Un curseur par occurrence' do: [:e | e selectAllFound])
      category: 'Édition'; yourself) enabled: [:e | e barMode == #find].
    (a name: #browseClass label: 'Navigateur de la classe' do: [:e | e view codeNavigation: 98]) category: 'Code'; shortcutText: 'Ctrl-B'.
    (a name: #implementors label: 'Implementors' do: [:e | e view codeNavigation: 109]) category: 'Code'; shortcutText: 'Ctrl-M'.
    (a name: #senders label: 'Senders' do: [:e | e view codeNavigation: 110]) category: 'Code'; shortcutText: 'Ctrl-N'.
    ((a name: #lineNumbers label: 'Numéros de ligne' do: [:e | e toggleLineNumbers])
      category: 'Affichage'; yourself) checked: [:e | e showsLineNumbers]
  ]
  TextEditor class >> defineKeys: k [
    super defineKeys: k.
    #(#('Alt-N' #newDocument) #('Ctrl-O' #openFile) #('Ctrl-S' #save) #('F12' #saveAs) #('Ctrl-F' #find)
      #('Ctrl-G' #findAgain) #('Ctrl-R' #replace) #('Ctrl-L' #goToLine) #('Ctrl-D' #nextOccurrence)
      #('Alt-Enter' #selectAllFound)) do: [:p | k bind: (p at: 1) to: (p at: 2)]
  ]
  "au-delà de cette taille (octets), un fichier est ouvert dans une PieceTable : lu à la demande,
   enregistré par morceaux"
  TextEditor class >> bigFileThreshold [ ^BigFile ]
  TextEditor class >> bigFileThreshold: n [ BigFile := n ]
  "chemin relatif au répertoire courant du processus appelant (un shell)"
  TextEditor class >> openIn: aDesktop file: aPath [
    | p |
    p := Fs absolute: aPath.
    (self runsInVmOn: aDesktop) ifTrue: [^RemoteApplication launch: self in: aDesktop document: p].
    ^self runNew: [:app | (app openIn: aDesktop) loadFile: p; yourself] in: aDesktop
      granting: [:app :cap | app grantPath: p by: cap]
  ]
  "dans sa VM par défaut (plan des applications en VM séparée, étape 5 ; avant : un vat léger) :
   ses pannes (tas plein, gros fichier) n'arrêtent pas la session ; les fichiers ouverts par le
   dialogue ou donnés par celui qui l'ouvre (edit fichier). Ouvert par un outil qui le configure
   (openIn: puis setText:…), il tourne dans l'hôte, dans un vat léger. La vérification des types
   d'un fichier .st enregistré, qui lit les globales du système, n'y marque rien"
  TextEditor class >> defaultPlacement [ ^#vm ]
  start [ self openIn: desktop ]
  openDocument: aPath [ self loadFile: aPath ]
  "un fichier déposé sur la fenêtre : l'éditeur ouvre le premier"
  TextEditor class >> acceptsDroppedFiles [ ^true ]
  acceptFiles: paths [ self loadFile: paths first ]
  barMode [ ^barMode ]
  openIn: aDesktop [
    self attachTo: aDesktop.
    view := EditorView new.
    view onChange: [:v | self updateTitle. self updateGutter].
    status := EditorStatus new editor: self.
    self makeFindBar.
    frame := BarFrame new.
    frame bar: findBar; body: view; showBar: false.
    split := SplitView vertical: (Array with: frame with: status).
    split weights: #(1 -1).
    window := self open: split title: 'Sans titre'.
    window menuBlock: [self menuEntries].
    window closeGuard: [:close | self confirmDiscardThen: close].
    window dirtyBlock: [self isModified].
    window focusView: view.
    savedVersion := view version.
    lastSearch := ''.
    lastReplace := ''.
    ^self
  ]
  window [ ^window ]
  view [ ^view ]
  "document sans fichier avec ce texte (non modifié : rien à enregistrer pour le fermer)"
  setText: aString name: aTitle [
    view text: aString.
    savedVersion := view version.
    textName := aTitle.
    self updateTitle
  ]
  path [ ^path ]
  isModified [ ^view version ~= savedVersion ]
  isSilentResult [ ^true ]
  name [
    | i |
    path isNil ifTrue: [^textName ifNil: ['Sans titre']].
    i := path size.
    [i > 0 and: [(path at: i) ~= $/]] whileTrue: [i := i - 1].
    ^path copyFrom: i + 1 to: path size
  ]
  pathString [ ^path isNil ifTrue: ['Sans titre'] ifFalse: [path] ]
  updateTitle [ window title: self name , (self isModified ifTrue: [' *'] ifFalse: ['']) ]
  "menu contextuel : les actions de l'application (menus Fichier, Édition, Code, Affichage)"
  menuEntries [ ^self contextMenuEntries ]

  "--- fichiers"
  "charge le fichier p (absolu) ; un fichier absent donne un document vide qui sera créé ; un gros
   fichier (plus de bigFileThreshold octets) reste sur le disque, lu à la demande (PieceTable)"
  loadFile: p [
    | text failed big |
    failed := false. big := false.
    (Fs exists: p)
      ifTrue: [
        big := (Fs size: p) > BigFile.
        text := [big ifTrue: [PieceTable onFile: p] ifFalse: [Fs read: p]]
          on: Error do: [:e | desktop message: 'Erreur : ' , e messageText. failed := true. nil].
        failed ifTrue: [^self].
        big ifTrue: [view buffer: text] ifFalse: [view text: text]]
      ifFalse: [view text: ''. desktop message: 'Nouveau fichier : ' , p].
    big ifTrue: [desktop message: 'Gros fichier, lu à la demande : ' , p].
    diskStamp := self stampOf: p.
    path := p.
    savedVersion := view version.
    self updateTitle.
    self updateGutter
  ]
  "le texte est-il lu à la demande dans son fichier (PieceTable) ?"
  isBigFile [ ^view buffer isKindOf: PieceTable ]
  "taille et date du fichier (nil s'il n'existe pas) : un changement par un autre programme se voit"
  stampOf: p [ ^(Fs exists: p) ifTrue: [Array with: (Fs size: p) with: (Fs mtime: p)] ifFalse: [nil] ]
  "le fichier lu à la demande a-t-il changé sur le disque depuis son ouverture ?"
  changedOnDisk [ ^self isBigFile and: [view buffer path notNil and: [(self stampOf: view buffer path) ~= diskStamp]]] 
  "enregistre dans p ; vrai si réussi. Gros fichier : écrit par morceaux dans un fichier temporaire
   renommé ensuite, puis relu depuis le nouveau fichier (curseur et annulation gardés) ; refusé si
   le fichier d'où il est lu a changé (le texte non modifié n'est plus là)"
  writeTo: p [
    | failed |
    failed := false.
    self changedOnDisk ifTrue: [
      desktop message: 'Le fichier a changé sur le disque depuis son ouverture : enregistrement refusé (' , view buffer path , ')'.
      ^false].
    [self isBigFile
      ifTrue: [view buffer writeTo: p. view rebase: (PieceTable onFile: p)]
      ifFalse: [Fs write: p with: view text]]
        on: Error do: [:e | desktop message: 'Erreur : ' , e messageText. failed := true].
    failed ifTrue: [^false].
    diskStamp := self stampOf: p.
    "le mot en cours est fermé : annuler la frappe qui suit ramène exactement à l'état enregistré"
    view closeUndoGroup.
    path := p.
    savedVersion := view version.
    self updateTitle.
    desktop message: 'Enregistré : ' , p.
    self checkTypesOf: p.
    ^true
  ]
  "un fichier Smalltalk enregistré est vérifié (sans être chargé) en arrière-plan : problèmes marqués
   dans le texte (⚠, Alt-T) s'il n'a pas changé entre-temps ; pas pour un plan"
  checkTypesOf: p [
    | src v |
    ((p endsWith: '.st') and: [TypeChecker enabled and: [self isBigFile not]]) ifFalse: [^view clearProblems].
    src := view text.
    (src startsWith: 'Outline title:') ifTrue: [^view clearProblems].
    v := view version.
    ToolJob run: [[TypeChecker checkSource: src] on: Error do: [:e | #()]] in: desktop then: [:ps |
      view showProblems: ps version: v.
      ps isEmpty ifFalse: [desktop message: 'Enregistré : ' , p , (TypeChecker summaryOf: ps)]]
  ]
  save [ self saveThen: [] ]
  "enregistre (en demandant le nom s'il n'y en a pas encore), puis aBlock si réussi"
  saveThen: aBlock [
    path isNil ifTrue: [^self saveAsThen: aBlock].
    (self writeTo: path) ifTrue: [aBlock value]
  ]
  saveAs [ self saveAsThen: [] ]
  saveAsThen: aBlock [
    desktop chooseNewFile: 'Enregistrer sous' initial: path then: [:p |
      (self writeTo: p) ifTrue: [aBlock value]]
  ]
  open [
    self confirmDiscardThen: [
      desktop chooseFile: 'Ouvrir' in: (path ifNotNil: [:p | Fs dirname: p]) filter: nil then: [:p | self loadFile: p]]
  ]
  newWindow [ TextEditor openIn: desktop ]

  "--- numéros de ligne : le haut de la fenêtre est la zone d'édition seule, ou (marge | zone)"
  showsLineNumbers [ ^gutter notNil ]
  gutter [ ^gutter ]
  toggleLineNumbers [
    self showsLineNumbers
      ifTrue: [gutter := nil. body := nil. self setTop: view]
      ifFalse: [
        gutter := LineNumbers new view: view.
        body := SplitView horizontal: (Array with: gutter with: view).
        body weights: (Array with: gutter preferredWidth negated with: 1).
        self setTop: body].
    window focusView: view.
    desktop invalidate
  ]
  setTop: aView [
    frame body: aView
  ]
  "la marge s'élargit avec le nombre de lignes"
  updateGutter [
    gutter isNil ifTrue: [^self].
    (body weights at: 1) negated = gutter preferredWidth
      ifFalse: [body weights: (Array with: gutter preferredWidth negated with: 1)]
  ]

  "--- recherche"
  lastSearch [ ^lastSearch ]
  findBar [ ^findBar ]
  "mode de la barre : #find, #line, nil (cachée)"
  barMode [ ^barMode ]
  makeFindBar [
    findBar := InputBar new.
    findBar onAccept: [:t | self barAccepted: t];
      onChange: [:t | barMode == #find ifTrue: [self incrementalFind: t]];
      onDeactivate: [self closeBar]
  ]
  openBar: label mode: aSymbol initial: aString keepOpen: aBoolean [
    barMode := aSymbol.
    frame showBar: true.
    findBar label: label; keepOpen: aBoolean.
    findBar activate: aString.
    desktop invalidate
  ]
  closeBar [
    barMode := nil.
    frame showBar: false.
    desktop invalidate
  ]
  "Ctrl-F : barre de recherche (le dernier motif est proposé) ; chaque frappe sélectionne la
   première occurrence depuis le point de départ ; Entrée ou Ctrl-G : la suivante ; Échap ferme"
  find [
    findOrigin := view selectionStart.
    self openBar: 'Rechercher :' mode: #find initial: lastSearch keepOpen: true
  ]
  incrementalFind: aString [
    | p |
    aString isEmpty ifTrue: [^view clearSelection].
    lastSearch := aString.
    p := view find: aString fromRow: (findOrigin at: 1) col: (findOrigin at: 2) wrap: true.
    p isNil ifTrue: [view clearSelection. ^desktop message: 'Introuvable : ' , aString].
    view selectFrom: (p at: 1) col: (p at: 2) to: (p at: 1) col: (p at: 2) + aString size
  ]
  barAccepted: aString [
    barMode == #find ifTrue: [
      aString isEmpty ifTrue: [^self].
      "Entrée sur un motif déjà sélectionné : le suivant"
      lastSearch := aString.
      ^self findAgain].
    barMode == #line ifTrue: [^self goToLineText: aString]
  ]
  "occurrence suivante du dernier motif (reprend au début du texte)"
  findAgain [
    | r |
    lastSearch isEmpty ifTrue: [^self find].
    r := view findNext: lastSearch.
    r isNil ifTrue: [^desktop message: 'Introuvable : ' , lastSearch].
    r == #wrapped ifTrue: [desktop message: 'Recherche reprise au début']
  ]
  "remplacement dans tout le texte, depuis la sélection ou le curseur (reprise au début jusqu'au
   point de départ) : chaque occurrence est sélectionnée et on choisit o (remplacer), n (passer),
   t (toutes les suivantes du parcours, une seule annulation) ; Échap arrête"
  replace [
    desktop prompt: 'Rechercher :' initial: lastSearch then: [:s |
      s isEmpty ifFalse: [
        lastSearch := s.
        desktop prompt: 'Remplacer « ' , s , ' » par :' initial: lastReplace then: [:t | | o |
          lastReplace := t.
          o := view selectionStart.
          self replace: s with: t from: o origin: o wrapped: false count: 0]]]
  ]
  "étape du remplacement : occurrence suivante à partir de start ; origin = point de départ (le
   parcours s'arrête quand il y revient après la reprise au début)"
  replace: s with: t from: start origin: origin wrapped: w count: n [
    | p wrapped o2 |
    p := view find: s fromRow: (start at: 1) col: (start at: 2) wrap: true.
    wrapped := w or: [p notNil and: [view position: p before: start]].
    (p isNil or: [wrapped and: [(view position: p before: origin) not]])
      ifTrue: [^desktop message: 'Remplacements : ' , n printString].
    view selectFrom: (p at: 1) col: (p at: 2) to: (p at: 1) col: (p at: 2) + s size.
    desktop choose: 'Remplacer ?' keys: 'ont' then: [:k |
      k = $o ifTrue: [
        view insert: t.
        "une occurrence remplacée avant le point de départ, sur sa ligne, le décale"
        o2 := ((p at: 1) = (origin at: 1) and: [(p at: 2) < (origin at: 2)])
          ifTrue: [Array with: (origin at: 1) with: (origin at: 2) + t size - s size]
          ifFalse: [origin].
        self replace: s with: t from: view searchStart origin: o2 wrapped: wrapped count: n + 1].
      k = $n ifTrue: [self replace: s with: t from: view searchStart origin: origin wrapped: wrapped count: n].
      k = $t ifTrue: [
        view clearSelection.
        desktop message: 'Remplacements : ' , (n + (view replaceAll: s with: t where: [:r :c | | q |
          q := Array with: r with: c.
          wrapped
            ifTrue: [(view position: q before: p) not and: [view position: q before: origin]]
            ifFalse: [(view position: q before: p) not or: [view position: q before: origin]]])) printString]]
  ]
  "tous les endroits du motif cherché deviennent des curseurs (barre fermée)"
  selectAllFound [
    | t n |
    t := findBar text.
    findBar deactivate.
    n := view selectAllOccurrences: t.
    desktop message: (n = 0 ifTrue: ['Introuvable : ' , t] ifFalse: [n printString , ' curseur(s)'])
  ]
  "Ctrl-L : numéro de ligne dans la barre du haut"
  goToLine [ self openBar: 'Aller à la ligne :' mode: #line initial: (view row + 1) printString keepOpen: false ]
  goToLineText: s [
    | n |
    n := s trimSeparators asInteger.
    n isNil
      ifTrue: [desktop message: 'Numéro de ligne invalide : ' , s]
      ifFalse: [view goToLine: n]
  ]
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
  edit file: path     edit a file (created when saved if it does not exist)
  edit file: path line: n   same, cursor on line n' ]
  desktop [ ^Desktop forCommands ifNil: [RunError signal: 'edit: no desktop (st -i --gui)'] ]
  value [ ^TextEditor openIn: self desktop ]
  file: aPath [ ^TextEditor openIn: self desktop file: aPath ]
  "ouvre le fichier et place le curseur à la ligne n"
  file: aPath line: n [
    | e |
    e := self file: aPath.
    e sync: [e view goToLine: n].
    ^e
  ]
  printOn: aStream [ aStream nextPutAll: 'edit' ]
]

Eval [
  Smalltalk at: 'edit' put: Edit new.
  Application register: TextEditor
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Application Array BarFrame Character Command Desktop Error FileEntry Fs InputBar Key PieceTable RemoteApplication RunError
  Smalltalk SplitView String TextView ToolJob TypeChecker Utf8 View WriteStream"
