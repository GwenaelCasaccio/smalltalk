"Application Présentation (épique #190, étape 4) : liste des diapositives, aperçu, texte DSL de la
 diapositive choisie (Ctrl-E le valide : relu par DeckReader, sans rien exécuter) ; fichiers .deck
 (le DSL) ; mode présentation en plein écran (F5 : depuis le début, F6 : depuis la diapositive
 choisie ; Échap en sort). Une présentation lue d'un fichier n'évalue pas son code « live » tant
 qu'on ne lui donne pas confiance."

Application subclass: DeckTool [
  | window list preview editor status deck listener path dirty showing presenting broadcast |
  DeckTool class >> appName [ ^'Présentation' ]
  DeckTool class >> appInitial [ ^$K ]
  DeckTool class >> appDescription [ ^'présentations d''objets vivants : diapositives en Smalltalk, feuilles et graphiques' ]
  DeckTool class >> appCategory [ ^'Organisation' ]
  DeckTool class >> defineActions: a [
    | act |
    super defineActions: a.
    act := [:name :label :cat :blk | (a name: name label: label do: blk) category: cat; yourself].
    act value: #newDeck value: 'Nouvelle présentation' value: 'Fichier' value: [:t | t newDeck].
    act value: #openFile value: 'Ouvrir…' value: 'Fichier' value: [:t | t openFile].
    act value: #save value: 'Enregistrer' value: 'Fichier' value: [:t | t save].
    act value: #saveAs value: 'Sous un autre nom…' value: 'Fichier' value: [:t | t saveAs].
    act value: #exportMarkdown value: 'Markdown : exporter…' value: 'Fichier' value: [:t | t export: #markdown].
    act value: #exportHtml value: 'HTML : exporter…' value: 'Fichier' value: [:t | t export: #html].
    act value: #undoDeck value: 'Annuler' value: 'Édition' value: [:t | t undo].
    act value: #redoDeck value: 'Rétablir' value: 'Édition' value: [:t | t redo].
    act value: #applyText value: 'Valider le texte' value: 'Diapositive' value: [:t | t applyText].
    act value: #newSlide value: 'Nouvelle diapositive' value: 'Diapositive' value: [:t | t newSlide].
    act value: #duplicateSlide value: 'Dupliquer' value: 'Diapositive' value: [:t | t duplicateSlide].
    act value: #removeSlide value: 'Supprimer' value: 'Diapositive' value: [:t | t removeSlide].
    act value: #slideUp value: 'Monter' value: 'Diapositive' value: [:t | t moveSlide: -1].
    act value: #slideDown value: 'Plus bas' value: 'Diapositive' value: [:t | t moveSlide: 1].
    act value: #presentStart value: 'Depuis le début' value: 'Présenter' value: [:t | t presentFrom: 1].
    act value: #presentHere value: 'Ici (diapositive choisie)' value: 'Présenter' value: [:t | t presentFrom: t selection].
    act value: #trust value: 'Confiance (code live)…' value: 'Présenter' value: [:t | t toggleTrust].
    act value: #broadcast value: 'Session partagée : diffuser…' value: 'Présenter' value: [:t | t askBroadcast]
  ]
  DeckTool class >> defineKeys: k [
    super defineKeys: k.
    k bind: 'Ctrl-N' to: #newSlide.
    k bind: 'Ctrl-S' to: #save.
    k bind: 'Ctrl-O' to: #openFile.
    k bind: 'Ctrl-Z' to: #undoDeck.
    k bind: 'Ctrl-Y' to: #redoDeck.
    k bind: 'Ctrl-E' to: #applyText.
    k bind: 'F5' to: #presentStart.
    k bind: 'F6' to: #presentHere
  ]
  DeckTool class >> emptyDeck [
    ^Deck title: 'Présentation' do: [:d |
      d titleSlide: 'Présentation' subtitle: 'sous-titre'.
      d slide: 'Première diapositive' do: [:s | s bullets: #('un point' 'un autre')]]
  ]
  start [ self openOn: self class emptyDeck ]
  DeckTool class >> openIn: aDesktop [ ^self openIn: aDesktop on: self emptyDeck ]
  DeckTool class >> openIn: aDesktop on: aDeck [ ^self runNew: [:app | app attachTo: aDesktop. app openOn: aDeck] in: aDesktop ]
  openOn: aDeck [
    | right h v |
    list := ListView new.
    list onSelect: [:s | self showSelected].
    list displayBlock: [:i | self labelOf: i].
    preview := SlideView new.
    editor := TextArea new.
    editor onChange: [:e | self textChanged].
    status := StatusBar new.
    right := Vertical new.
    right add: preview size: (Constraint fr: 3).
    right add: editor size: (Constraint fr: 2).
    h := Horizontal new.
    h add: list size: (Constraint fixed: 26).
    h add: right size: (Constraint fr: 1).
    v := Vertical new.
    v add: h size: (Constraint fr: 1).
    v add: status size: (Constraint fixed: 1).
    window := self open: v title: 'Présentation'.
    self setDeck: aDeck.
    ^self
  ]
  "--- présentation"
  deck [ ^deck ]
  list [ ^list ]
  preview [ ^preview ]
  editor [ ^editor ]
  window [ ^window ]
  status [ ^status ]
  path [ ^path ]
  selection [ ^list selection max: 1 ]
  setDeck: aDeck [
    (deck notNil and: [listener notNil]) ifTrue: [deck removeListener: listener].
    deck := aDeck.
    listener := [:d | self deckChanged].
    deck onChange: listener.
    preview deck: deck.
    window title: 'Présentation : ' , deck title.
    self refreshList.
    list selection: (deck size = 0 ifTrue: [0] ifFalse: [1]).
    self showSelected.
    window focusView: list
  ]
  stopped [
    self stopBroadcast.
    (deck notNil and: [listener notNil]) ifTrue: [deck removeListener: listener]
  ]
  refreshList [ list items: (1 to: deck size) asArray ]
  labelOf: i [
    | s |
    i > deck size ifTrue: [^''].
    s := deck at: i.
    ^(i printString , '. ') , (s layout == #section ifTrue: ['§ '] ifFalse: ['']) , s title
  ]
  deckChanged [
    self refreshList.
    list selectSilently: (showing ifNil: [1]).
    self showSelected.
    self sendDeck
  ]
  "la diapositive choisie dans l'aperçu et son texte dans l'éditeur"
  showSelected [
    | i |
    i := list selection.
    (i = 0 or: [deck size = 0]) ifTrue: [showing := nil. editor text: ''. ^self updateStatus].
    showing := i min: deck size.
    preview goTo: showing.
    editor text: (deck at: showing) dslString.
    dirty := false.
    self updateStatus
  ]
  textChanged [ dirty := true. self updateStatus ]
  updateStatus [
    | s |
    s := deck size printString , ' diapositives'.
    showing isNil ifFalse: [s := s , ' · ' , showing printString , ' / ' , deck size printString].
    deck isTrusted ifFalse: [s := s , ' · sans confiance (code non évalué)'].
    dirty == true ifTrue: [s := s , ' · texte modifié : Ctrl-E pour valider'].
    status left: s
  ]
  "Ctrl-E : le texte de l'éditeur remplace la diapositive (une erreur est montrée, rien ne change)"
  applyText [
    showing isNil ifTrue: [^self].
    [deck replaceSlideAt: showing withSource: editor text] on: DeckError do: [:e | ^status left: 'Erreur : ' , e messageText].
    dirty := false
  ]
  newSlide [
    | i |
    i := (showing ifNil: [0]) + 1.
    showing := i.
    deck insertSlide: (Slide title: 'Nouvelle diapositive' layout: #content) at: i
  ]
  duplicateSlide [ showing isNil ifFalse: [deck duplicateSlideAt: showing. showing := showing + 1. self deckChanged] ]
  removeSlide [
    showing isNil ifTrue: [^self].
    deck removeSlideAt: showing.
    showing := (showing min: deck size) max: 1
  ]
  moveSlide: d [
    showing isNil ifTrue: [^self].
    (deck moveSlideAt: showing by: d) isNil ifTrue: [^self].
    showing := showing + d.
    self deckChanged
  ]
  undo [ deck undo isNil ifTrue: [status left: 'Rien à annuler'] ]
  redo [ deck redo isNil ifTrue: [status left: 'Rien à rétablir'] ]
  newDeck [ path := nil. self setDeck: self class emptyDeck ]
  toggleTrust [
    deck isTrusted ifTrue: [deck trusted: false. preview renderer forgetResults. ^self updateStatus].
    desktop confirm: 'Évaluer le code « live » de cette présentation (accès à tout le système) ?' then: [:ok |
      ok == true ifTrue: [deck trusted: true. preview renderer forgetResults. self updateStatus. preview invalidate]]
  ]
  "--- fichiers : le DSL (.deck), relu sans rien exécuter"
  fs [ ^Fs ]
  openFile [ desktop chooseFile: 'Ouvrir une présentation' in: (path ifNotNil: [:p | self fs dirname: p]) filter: '*.deck' then: [:p | self loadFile: p] ]
  loadFile: aPath [
    | d |
    d := [Deck fromString: (self fs read: aPath)] on: Error do: [:e | ^desktop message: 'Lecture impossible : ' , e messageText].
    path := aPath.
    self setDeck: d
  ]
  save [ path isNil ifTrue: [^self saveAs]. self writeTo: path ]
  saveAs [ desktop chooseNewFile: 'Enregistrer la présentation' initial: (path ifNil: [deck title , '.deck']) then: [:p | path := p. self writeTo: p] ]
  writeTo: aPath [
    [self fs write: aPath with: deck dslString] on: Error do: [:e | ^desktop message: 'Écriture impossible : ' , e messageText].
    desktop message: 'Enregistrée : ' , aPath
  ]
  "Markdown ou page HTML autonome (99-deckexport.st)"
  export: aFormat [
    | ext |
    ext := aFormat == #html ifTrue: ['.html'] ifFalse: ['.md'].
    desktop chooseNewFile: 'Exporter la présentation' initial: deck title , ext then: [:p |
      [self fs write: p with: (aFormat == #html ifTrue: [deck asHtml] ifFalse: [deck asMarkdown])]
        on: Error do: [:e | ^desktop message: 'Écriture impossible : ' , e messageText].
      desktop message: 'Exportée : ' , p]
  ]
  "--- mode présentation : une fenêtre de la diapositive en plein écran"
  presentFrom: i [
    | v w |
    deck size = 0 ifTrue: [^self].
    dirty == true ifTrue: [self applyText].
    v := SlideView new.
    v deck: deck; renderer: preview renderer; mode: #present.
    v goTo: i.
    w := self open: v title: deck title.
    w focusView: v.
    v onMove: [:k | list selectSilently: k. showing := k. preview goTo: k. self sendPosition: v].
    v onExit: [presenting := nil. desktop exitFullScreen. desktop close: w. self showSelected].
    presenting := v.
    self sendDeck.
    desktop fullScreen: w.
    ^v
  ]
  "--- diffusion (99-deckshared.st) : la présentation suivie par une session répliquée"
  broadcastLink [ ^broadcast ]
  presenting [ ^presenting ]
  "rejoint (ou crée) la salle aRoom du réflecteur anAddress et y présente ; les déplacements du
   mode présentation et les éditions suivent"
  broadcast: aRoom at: anAddress [
    | l |
    self stopBroadcast.
    l := SharedModelView join: aRoom at: anAddress model: #SharedDeckModel onEvent: [:e |
      e = #(#joined) ifTrue: [self post: [self sendDeck]].
      e = #(#failed) ifTrue: [self post: [desktop message: 'Diffusion impossible : ' , (SharedModelView labelOf: aRoom)]]].
    broadcast := l.
    ^l
  ]
  "position diffusée : celle du mode présentation, sinon la diapositive choisie"
  sendDeck [
    | l v |
    l := self broadcastLink.
    l isNil ifTrue: [^self].
    v := presenting.
    l do: #present:at:step: with: {deck dslString. v isNil ifTrue: [self selection] ifFalse: [v index]. v isNil ifTrue: [0] ifFalse: [v step]}
  ]
  sendPosition: aView [
    | l |
    l := self broadcastLink.
    l isNil ifFalse: [l do: #go:step: with: {aView index. aView step}]
  ]
  stopBroadcast [
    | l |
    l := self broadcastLink.
    l isNil ifTrue: [^self].
    l do: #stop with: #().
    l close.
    broadcast := nil
  ]
  askBroadcast [
    self broadcastLink isNil ifFalse: [self stopBroadcast. ^desktop message: 'Diffusion arrêtée'].
    desktop prompt: 'Salle (salle ou salle#secret) :' initial: '' then: [:room |
      room isEmpty ifFalse: [
        desktop prompt: 'Réflecteur :' initial: Platform current reflectorAddress then: [:addr |
          self broadcast: room at: addr]]]
  ]
]

Command subclass: DeckCommand [
  helpText [ ^'deck                 open a new presentation (desktop)
  deck on: aDeck       open a presentation (Deck title:do:)' ]
  desktop [ ^Desktop forCommands ifNil: [RunError signal: 'deck: no desktop (st -i --gui)'] ]
  value [ ^DeckTool openIn: self desktop ]
  on: aDeck [ ^DeckTool openIn: self desktop on: aDeck ]
  printOn: aStream [ aStream nextPutAll: 'deck' ]
]

Eval [
  Smalltalk at: 'deck' put: DeckCommand new.
  Application register: DeckTool
]

"requires: Application Array Command Constraint Deck DeckError Desktop Error Fs Horizontal ListView Platform
  RunError SharedModelView Slide SlideView Smalltalk StatusBar TextArea Vertical"
