"Noyau : fenêtres et bureau. Le bureau occupe tout l'écran : barre du haut (menu ≡ et liste des
 fenêtres), zone des fenêtres, barre d'état. Deux dispositions basculables à chaud (F2) :
 #floating (fenêtres superposées, déplaçables, redimensionnables) et #tiling (pavage par un arbre de
 découpes façon i3). L'arbre est toujours tenu à jour ; chaque fenêtre garde sa géométrie flottante.
 Les fenêtres ont des bornes absolues (écran) et pas de parent."

Terminal class extend [
  "écrit directement sur le terminal, même si le Transcript est redirigé"
  write: aString [ self primPutString: aString ]
]

View subclass: Window [
  | title content floatBounds focusView capture onKey onClose active desktop menuBlock closeGuard dirtyBlock keymap actions application buffer bufferCanvas |
  Window class >> on: aView title: aString [ ^self new setContent: aView title: aString ]
  setContent: aView title: aString [
    content := aView.
    content parent: self.
    title := aString.
    active := false.
    floatBounds := Rect x: 0 y: 0 width: 40 height: 12
  ]
  title [ ^title ]
  title: aString [ title := aString ]
  content [ ^content ]
  children [ ^Array with: content ]
  contentX [ ^1 ]
  contentY [ ^1 ]
  desktop [ ^desktop ]
  desktop: aDesktop [ desktop := aDesktop ]
  "application de la fenêtre (93-desktopapps.st), nil pour une fenêtre sans application"
  application [ ^application ]
  application: anApp [ application := anApp ]
  floatBounds [ ^floatBounds ]
  floatBounds: aRect [ floatBounds := aRect ]
  "raccourcis propres à la fenêtre : [:ev | true si traité], essayés avant la vue focalisée"
  onKey: aBlock [ onKey := aBlock ]
  "raccourcis et actions de la fenêtre (couche « fenêtre » du dispatcher : la cible des actions est
   la fenêtre)"
  keymap [ ^keymap ifNil: [keymap := Keymap new] ]
  hasKeymap [ ^keymap notNil ]
  hasActions [ ^actions notNil and: [actions isEmpty not] ]
  "vue focalisée connue, sans la revalider (parcours de toutes les vues) : pour les keymaps"
  knownFocusView [ ^focusView ]
  keymap: aKeymap [ keymap := aKeymap ]
  actions [ ^actions ifNil: [actions := ActionSet new] ]
  actionNamed: aSymbol [ ^actions isNil ifTrue: [nil] ifFalse: [actions at: aSymbol] ]
  "lie une séquence à une action de la fenêtre (créée) : window bind: 'Ctrl-S' name: #save label: 'Enregistrer' do: [:w | ]"
  bind: aSequence name: aSymbol label: aString do: aBlock [
    self actions name: aSymbol label: aString do: aBlock.
    ^self keymap bind: aSequence to: aSymbol
  ]
  onClose: aBlock [ onClose := aBlock ]
  "garde de fermeture : [:fermer | ... fermer value] (ex. confirmer l'abandon de modifications)"
  closeGuard: aBlock [ closeGuard := aBlock ]
  closeGuard [ ^closeGuard ]
  "[ vrai si la fenêtre a des modifications non enregistrées ] (confirmation en quittant le bureau)"
  dirtyBlock: aBlock [ dirtyBlock := aBlock ]
  isDirty [ ^dirtyBlock notNil and: [dirtyBlock value] ]
  "entrées supplémentaires du menu contextuel : [ collection d'Associations ]"
  menuBlock: aBlock [ menuBlock := aBlock ]
  closed [ onClose isNil ifFalse: [onClose value: self] ]
  minWidth [ ^12 ]
  minHeight [ ^4 ]
  layout [ content bounds: (Rect x: 0 y: 0 width: (bounds width - 2 max: 0) height: (bounds height - 2 max: 0)) ]

  "--- focus"
  isActive [ ^active ]
  active: aBoolean [
    active := aBoolean.
    self focusView isNil ifFalse: [focusView focused: aBoolean]
  ]
  focusables [ ^content focusableViews ]
  focusView [
    | fs |
    (focusView notNil and: [(self focusables includes: focusView)]) ifTrue: [^focusView].
    fs := self focusables.
    focusView := fs isEmpty ifTrue: [nil] ifFalse: [fs first].
    focusView isNil ifFalse: [focusView focused: active].
    ^focusView
  ]
  focusView: aView [
    self focusView isNil ifFalse: [focusView focused: false].
    focusView := aView.
    aView focused: active
  ]
  cycleFocus: n [
    | fs i |
    fs := self focusables.
    fs isEmpty ifTrue: [^self].
    i := fs indexOf: self focusView.
    self focusView: (fs at: (i - 1 + n) \\ fs size + 1)
  ]

  "--- dessin"
  drawOn: c [
    | t frame titleAttr |
    t := self theme.
    frame := active ifTrue: [t borderFocus] ifFalse: [t border].
    titleAttr := active ifTrue: [t titleFocus] ifFalse: [t title].
    "le contenu recouvre tout l'intérieur : seul le cadre est dessiné ici"
    c box: c bounds style: (active ifTrue: [#double] ifFalse: [#single]) attr: frame.
    title isEmpty ifFalse: [
      c text: ' ', title, ' ' x: 2 y: 0 width: ((Utf8 columnsOf: title) + 2 min: c width - 6) attr: titleAttr].
    c width >= 8 ifTrue: [c text: '×' x: c width - 3 y: 0 attr: frame].
    self drawChildrenOn: c.
    self dialog isNil ifFalse: [self drawDialogOn: c]
  ]
  "--- tampon : la fenêtre (cadre et contenu) est dessinée dans son propre écran, que le bureau
   recopie à sa place (composition) ; canevas aux coordonnées de l'écran (absolues) qui écrit dans
   le tampon"
  buffer [ ^buffer ]
  "gardé tant que la fenêtre ne bouge pas et que le tampon est le même"
  bufferCanvas [
    (bufferCanvas notNil and: [bufferCanvas screen == buffer and: [bufferCanvas originX = bounds x negated and: [bufferCanvas originY = bounds y negated]]])
      ifFalse: [bufferCanvas := Canvas basicNew setScreen: buffer x: bounds x negated y: bounds y negated clip: buffer bounds].
    ^bufferCanvas
  ]
  hasBufferOfSize [ ^buffer notNil and: [buffer width = bounds width and: [buffer height = bounds height]] ]
  "redessine toute la fenêtre dans son tampon (refait à la taille de la fenêtre si besoin)"
  renderBuffer [
    self hasBufferOfSize ifFalse: [buffer := Screen width: (bounds width max: 1) height: (bounds height max: 1)].
    buffer hideCursor.
    self drawOn: (self bufferCanvas sub: bounds)
  ]
  "ne redessine que les vues marquées si possible (partialRedraw), sinon toute la fenêtre"
  renderDirty [
    (self partialRedraw and: [self hasBufferOfSize and: [self drawDirtyOn: self bufferCanvas]]) ifFalse: [self renderBuffer]
  ]
  "recopie le tampon sur l'écran, dans clip ; curseur de la fenêtre active"
  compositeOn: aScreen clip: aRect [
    buffer isNil ifTrue: [^self].
    aScreen blit: buffer x: bounds x y: bounds y clip: aRect.
    (active and: [buffer isCursorShown]) ifTrue: [
      (aRect containsX: buffer cursorX + bounds x y: buffer cursorY + bounds y) ifTrue: [
        aScreen cursorX: buffer cursorX + bounds x y: buffer cursorY + bounds y; showCursor]]
  ]
  isCloseX: x y: y [ ^y = 0 and: [x = (bounds width - 3)] ]
  isTitleX: x y: y [ ^y = 0 and: [(self isCloseX: x y: y) not] ]
  isCornerX: x y: y [ ^x >= (bounds width - 2) and: [y = (bounds height - 1)] ]
  isFrameX: x y: y [ ^x = 0 or: [y = 0 or: [x = (bounds width - 1) or: [y = (bounds height - 1)]]] ]

  "--- événements"
  handleKey: ev [
    | c v |
    c := Key code: ev.
    "dialogue de la fenêtre : il reçoit toutes les touches"
    self dialog isNil ifFalse: [^self dialog handleKey: ev].
    (onKey notNil and: [onKey value: ev]) ifTrue: [^true].
    c = (Key function: 6) ifTrue: [self cycleFocus: ((Key shift: ev) ifTrue: [-1] ifFalse: [1]). ^true].
    v := self focusView.
    (c = Key tab and: [Key shift: ev]) ifTrue: [self cycleFocus: -1. ^true].
    (c = Key tab and: [v isNil or: [v wantsTab not]]) ifTrue: [self cycleFocus: 1. ^true].
    v isNil ifTrue: [^false].
    (v handleKey: ev) ifTrue: [^true].
    "touche non traitée : elle remonte aux parents de la vue (bubbleKey:)"
    v := v parent.
    [v notNil and: [v ~~ self]] whileTrue: [(v bubbleKey: ev) ifTrue: [^true]. v := v parent].
    ^false
  ]
  "--- dessin partiel : la fenêtre ne redessine que ses vues marquées (invalidate)"
  partialRedraw [ ^(self propertyAt: #partial) == true ]
  partialRedraw: aBoolean [ self propertyAt: #partial put: aBoolean ]
  noteDirty: aView [
    | d |
    d := self propertyAt: #dirty.
    d isNil ifTrue: [d := self propertyAt: #dirty put: IdentitySet new].
    d add: aView
  ]
  takeDirty [ | d | self hasProps ifFalse: [^nil]. d := self propertyAt: #dirty. d isNil ifFalse: [self propertyAt: #dirty put: nil]. ^d ]
  "redessine les vues marquées (ou toute la fenêtre si l'une n'est plus dans l'arbre) ; vrai si
   un dessin partiel a suffi ; aCanvas : coordonnées absolues (l'écran, ou bufferCanvas)"
  drawDirtyOn: aCanvas [
    | d |
    d := self takeDirty.
    (d isNil or: [d isEmpty]) ifTrue: [^false].
    d do: [:v | (v enclosingWindow == self) ifFalse: [^false]].
    d do: [:v | v drawOn: (aCanvas sub: (Rect x: v absoluteX y: v absoluteY width: v width height: v height))].
    ^true
  ]
  "m en coordonnées de la fenêtre"
  handleMouse: m [
    | target |
    self dialog isNil ifFalse: [^self dialogMouse: m].
    target := capture.
    target isNil ifTrue: [
      ((m x between: 1 and: bounds width - 2) and: [m y between: 1 and: bounds height - 2]) ifFalse: [^false].
      target := content viewAtX: m x - 1 y: m y - 1].
    m isPress ifTrue: [
      capture := target.
      (target canFocus and: [m isLeft]) ifTrue: [self focusView: target]].
    m isRelease ifTrue: [capture := nil].
    ^target handleMouse: (m translatedX: bounds x - target absoluteX y: bounds y - target absoluteY)
  ]
  releaseCapture [ capture := nil ]
  "vue sous le point (coordonnées de la fenêtre) et point local : #(vue x y), ou nil hors du contenu"
  viewAtWindowX: lx y: ly [
    | v |
    ((lx between: 1 and: bounds width - 2) and: [ly between: 1 and: bounds height - 2]) ifFalse: [^nil].
    v := content viewAtX: lx - 1 y: ly - 1.
    v isNil ifTrue: [^nil].
    ^{v. lx + bounds x - v absoluteX. ly + bounds y - v absoluteY}
  ]
  "entrées du menu contextuel"
  menuEntries [
    | r |
    r := OrderedCollection new.
    menuBlock isNil ifFalse: [r addAll: menuBlock value].
    r add: 'Zoom' -> [desktop toggleZoom].
    r add: 'Fermer' -> [desktop close: self].
    ^r
  ]
]

"Arbre du pavage : une feuille porte une fenêtre, une découpe des enfants côte à côte (#horizontal)
 ou empilés (#vertical) avec des poids."
Object subclass: Tile [
  | parent window orientation kids weights |
  Tile class >> leaf: aWindow [ ^self basicNew setWindow: aWindow ]
  Tile class >> split: o [ ^self basicNew setSplit: o ]
  setWindow: w [ window := w ]
  setSplit: o [ orientation := o. kids := OrderedCollection new. weights := OrderedCollection new ]
  isLeaf [ ^window notNil ]
  window [ ^window ]
  window: w [ window := w ]
  parent [ ^parent ]
  parent: t [ parent := t ]
  kids [ ^kids ]
  weights [ ^weights ]
  orientation [ ^orientation ]
  orientation: o [ orientation := o ]
  isHorizontal [ ^orientation == #horizontal ]
  add: aTile weight: w at: i [ kids add: aTile beforeIndex: i. weights add: w beforeIndex: i. aTile parent: self ]
  indexOf: aTile [ ^kids indexOf: aTile ]
  removeKid: aTile [ | i | i := kids indexOf: aTile. kids removeIndex: i. weights removeIndex: i ]
  leavesInto: aCollection [
    self isLeaf ifTrue: [aCollection add: self] ifFalse: [kids do: [:k | k leavesInto: aCollection]]
  ]
  leafFor: aWindow [
    | r |
    self isLeaf ifTrue: [^window == aWindow ifTrue: [self] ifFalse: [nil]].
    kids do: [:k | r isNil ifTrue: [r := k leafFor: aWindow]].
    ^r
  ]
  "tailles des enfants sur une longueur n"
  sizesFor: n [
    | sum r acc |
    sum := 0. weights do: [:w | sum := sum + w].
    sum = 0 ifTrue: [sum := 1].
    r := Array new: kids size.
    acc := 0.
    1 to: kids size do: [:i |
      r at: i put: (i = kids size ifTrue: [n - acc] ifFalse: [n * (weights at: i) // sum]).
      acc := acc + (r at: i)].
    ^r
  ]
  "rectangle de chaque enfant dans rect"
  rectsIn: r [
    | sz pos out |
    sz := self sizesFor: (self isHorizontal ifTrue: [r width] ifFalse: [r height]).
    pos := self isHorizontal ifTrue: [r x] ifFalse: [r y].
    out := Array new: kids size.
    1 to: kids size do: [:i |
      out at: i put: (self isHorizontal
        ifTrue: [Rect x: pos y: r y width: (sz at: i) height: r height]
        ifFalse: [Rect x: r x y: pos width: r width height: (sz at: i)]).
      pos := pos + (sz at: i)].
    ^out
  ]
  layoutIn: r [
    | rs |
    self isLeaf ifTrue: [^window bounds: r].
    rs := self rectsIn: r.
    1 to: kids size do: [:i | (kids at: i) layoutIn: (rs at: i)]
  ]
  "frontière entre deux enfants à la position p (absolue) dans rect : #(tile index) ou nil"
  boundaryAt: p cross: q in: r [
    | rs found |
    self isLeaf ifTrue: [^nil].
    rs := self rectsIn: r.
    1 to: kids size - 1 do: [:i |
      (self isHorizontal
        ifTrue: [((rs at: i) right - 1 = p or: [(rs at: i) right = p]) and: [q between: r y and: r bottom - 1]]
        ifFalse: [((rs at: i) bottom - 1 = p or: [(rs at: i) bottom = p]) and: [q between: r x and: r right - 1]])
        ifTrue: [^Array with: self with: i]].
    found := nil.
    1 to: kids size do: [:i |
      (found isNil and: [((rs at: i) containsX: (self isHorizontal ifTrue: [p] ifFalse: [q]) y: (self isHorizontal ifTrue: [q] ifFalse: [p]))])
        ifTrue: [found := (kids at: i) boundaryAt: p cross: q in: (rs at: i)]].
    ^found
  ]
  "place la frontière i à la position p (dans rect)"
  moveBoundary: i to: p in: r [
    | rs start both a |
    rs := self rectsIn: r.
    start := self isHorizontal ifTrue: [(rs at: i) x] ifFalse: [(rs at: i) y].
    both := self isHorizontal ifTrue: [(rs at: i) width + (rs at: i + 1) width] ifFalse: [(rs at: i) height + (rs at: i + 1) height].
    a := ((p - start + 1) max: 4) min: both - 4.
    1 to: kids size do: [:k |
      weights at: k put: (self isHorizontal ifTrue: [(rs at: k) width] ifFalse: [(rs at: k) height])].
    weights at: i put: a; at: i + 1 put: both - a
  ]
  "rectangle de ce nœud (en partant de la racine)"
  rectIn: rootRect [
    | r |
    parent isNil ifTrue: [^rootRect].
    r := parent rectIn: rootRect.
    ^(parent rectsIn: r) at: (parent indexOf: self)
  ]
  printOn: aStream [
    self isLeaf ifTrue: [^aStream nextPutAll: window title].
    aStream nextPutAll: (self isHorizontal ifTrue: ['H['] ifFalse: ['V[']).
    1 to: kids size do: [:i | i > 1 ifTrue: [aStream space]. (kids at: i) printOn: aStream].
    aStream nextPut: $]
  ]
]

"Invite du bureau (overlay sur la barre du bas) : une ligne de saisie (texte proposé
 sélectionné ; Entrée valide, Échap annule) ou une question oui/non (o/y = oui, n = non, Échap annule), ou un choix parmi quelques touches
 (choose:keys: : la réponse est la lettre, en minuscule). onClose: reçoit la réponse
 (String, true/false, Character) ou nil si annulée."
View subclass: PromptBox [
  | label input confirm choices onClose |
  PromptBox class >> label: aString initial: text [ ^self new setLabel: aString initial: text confirm: false ]
  PromptBox class >> confirm: aString [ ^self new setLabel: aString initial: '' confirm: true ]
  PromptBox class >> choose: aString keys: keys [ ^(self new setLabel: aString initial: '' confirm: true) setChoices: keys ]
  setChoices: keys [
    | s |
    choices := keys.
    s := WriteStream on: (String new: 16).
    1 to: keys size do: [:i | i > 1 ifTrue: [s nextPut: $/]. s nextPut: (keys at: i)].
    label := (label copyFrom: 1 to: label size - 6) , '(' , s contents , ') '
  ]
  setLabel: aString initial: text confirm: aBoolean [
    label := aString , ' '.
    confirm := aBoolean.
    confirm ifTrue: [label := label , '(o/n) '].
    input := LineInput new.
    "une hauteur avant moveToEnd : sinon le défilement cacherait la ligne"
    input bounds: (Rect x: 0 y: 0 width: 80 height: 1).
    input text: text.
    "le texte proposé est sélectionné : taper le remplace (une flèche le garde)"
    "(sur un texte vide, une sélection vide resterait ancrée et mangerait la première lettre)"
    text isEmpty ifTrue: [input moveToEnd] ifFalse: [input selectAll].
    input focused: true.
    input onAccept: [:s | self close: s]
  ]
  label [ ^label ]
  input [ ^input ]
  isConfirm [ ^confirm ]
  canFocus [ ^true ]
  onClose: aBlock [ onClose := aBlock ]
  close: answer [ onClose isNil ifFalse: [onClose value: answer] ]
  drawOn: c [
    | t w |
    t := self theme.
    c fill: c bounds attr: t status.
    c text: label x: 0 y: 0 attr: t status.
    confirm ifTrue: [^c cursorX: (Utf8 columnsOf: label) y: 0].
    w := Utf8 columnsOf: label.
    input bounds: (Rect x: w y: 0 width: (c width - w max: 1) height: 1).
    input scrollToCursor.
    input drawOn: (c sub: input bounds)
  ]
  handleKey: ev [
    | c |
    c := Key code: ev.
    c = Key escape ifTrue: [self close: nil. ^true].
    choices notNil ifTrue: [
      (c < 128 and: [choices includes: (Character value: c) asLowercase])
        ifTrue: [self close: (Character value: c) asLowercase].
      ^true].
    confirm ifTrue: [
      (c = 111 or: [c = 121 or: [c = 79 or: [c = 89]]]) ifTrue: [self close: true. ^true].
      (c = 110 or: [c = 78]) ifTrue: [self close: false. ^true].
      ^true].
    input handleKey: ev.
    ^true
  ]
  handleMouse: m [ ^true ]
]

"flux écrit par plusieurs processus et lu par l'interface : depuis un autre processus que celui
 de l'interface, l'écriture passe par la file du bureau (defer:)"
Object subclass: DeferredStream [
  | desktop stream |
  DeferredStream class >> on: aStream desktop: aDesktop [ ^self basicNew setStream: aStream desktop: aDesktop ]
  setStream: aStream desktop: aDesktop [ stream := aStream. desktop := aDesktop ]
  nextPutAll: aString [
    desktop isUIProcess ifTrue: [^stream nextPutAll: aString].
    desktop defer: [stream nextPutAll: aString].
    ^aString
  ]
  nextPut: c [
    desktop isUIProcess ifTrue: [^stream nextPut: c].
    desktop defer: [stream nextPut: c].
    ^c
  ]
  size [ ^stream size ]
  contents [ ^stream contents ]
  isEmpty [ ^stream isEmpty ]
  reset [ stream reset ]
  "les autres messages (nl, tab, print:…) sont transmis au flux, par la file hors de l'interface"
  doesNotUnderstand: aMessage [
    desktop isUIProcess ifTrue: [^stream perform: aMessage selector withArguments: aMessage arguments].
    desktop defer: [stream perform: aMessage selector withArguments: aMessage arguments].
    ^nil
  ]
]

"Processus : la boucle du bureau tourne dans le processus de l'interface (priorité 5, préempte les
 calculs) ; lui seul touche aux vues. Les autres processus passent par la file : `defer:` (sans
 attendre) ou `sync:` (attend le résultat). Les do-it des outils tournent dans des processus de
 calcul (ToolJob, priorité 4, tranches de temps actives pendant le bureau)."
"mesures du bureau qui tourne : événements traités et images envoyées au terminal (nombre, durée
 totale et maximale en µs de Delay clock, virtuelle sous les harnais)"
Object subclass: DesktopStats [
  | events eventTotal eventMax frames frameTotal frameMax |
  DesktopStats class >> new [ ^self basicNew reset ]
  reset [ events := 0. eventTotal := 0. eventMax := 0. frames := 0. frameTotal := 0. frameMax := 0 ]
  events [ ^events ]
  eventMicros [ ^eventTotal ]
  eventMaxMicros [ ^eventMax ]
  frames [ ^frames ]
  frameMicros [ ^frameTotal ]
  frameMaxMicros [ ^frameMax ]
  noteEvent: us [ events := events + 1. eventTotal := eventTotal + us. eventMax := eventMax max: us ]
  noteFrame: us [ frames := frames + 1. frameTotal := frameTotal + us. frameMax := frameMax max: us ]
  printOn: aStream [
    aStream nextPutAll: 'events '; print: events; nextPutAll: ' ('; print: eventTotal // 1000; nextPutAll: ' ms, max ';
      print: eventMax // 1000; nextPutAll: ' ms) frames '; print: frames; nextPutAll: ' ('; print: frameTotal // 1000;
      nextPutAll: ' ms, max '; print: frameMax // 1000; nextPutAll: ' ms)'
  ]
]

View subclass: Desktop [
  | screen windows opened tiles mode zoomed overlay quit drag message transcript damage seen deferred uiProcess tipView hoverPending hoverArmed hoverSem hoverProc keys applications foreground stats pendingEvent |
  Current := nil.
  LastStats := nil.
  "durée maximale (µs) d'une suite d'événements traités sans redessiner"
  MaxBatchMicros := 500000.
  Desktop class >> maxBatchMicros [ ^MaxBatchMicros ]
  "0 : une image après chaque événement (comme avant le regroupement)"
  Desktop class >> maxBatchMicros: us [ MaxBatchMicros := us ]
  "mesures du dernier bureau qui a tourné"
  Desktop class >> lastStats [ ^LastStats ]
  "survol : délai (ms) avant la bulle ; 0 = tout de suite"
  HoverDelay := 300.
  Desktop class >> hoverDelay [ ^HoverDelay ]
  Desktop class >> hoverDelay: ms [ HoverDelay := ms ]
  Tools := nil.
  Desktop class >> current [ ^Current ]
  "bureau des commandes du shell (edit, outline…) : celui du ShellTool qui les exécute (variable
   #desktop du processus), sinon le bureau qui tourne"
  Desktop class >> forCommands [ ^(Processor activeProcess environment at: #desktop ifAbsent: [nil]) ifNil: [Current] ]
  "outils du menu principal : libellé -> [:desktop | ]"
  Desktop class >> tools [ Tools isNil ifTrue: [Tools := OrderedCollection new]. ^Tools ]
  Desktop class >> registerTool: aString action: aBlock [
    | old |
    old := nil.
    self tools do: [:a | a key = aString ifTrue: [old := a]].
    old isNil ifTrue: [self tools add: aString -> aBlock] ifFalse: [old value: aBlock]
  ]
  Desktop class >> on: aScreen [ ^self new setScreen: aScreen ]
  "actions du bureau (cible : le bureau) et keymap partagée #desktop (~/.st/keys.st peut la
   changer : (Keymap shared: #desktop) bind: 'Alt-Q' to: #quit)"
  Actions := nil.
  Desktop class >> actions [ Actions isNil ifTrue: [Actions := self defaultActions]. ^Actions ]
  Desktop class >> defaultActions [
    | a |
    a := ActionSet new.
    a name: #quit label: 'Quitter' do: [:d | d quit].
    a name: #help label: 'Aide' do: [:d | d showHelp].
    a name: #toggleMode label: 'Flottant / pavage' do: [:d | d toggleMode].
    a name: #toggleZoom label: 'Zoom' do: [:d | d toggleZoom].
    (a name: #closeWindow label: 'Fermer la fenêtre' do: [:d | d close: d active]) enabled: [:d | d active notNil].
    a name: #nextWindow label: 'Fenêtre suivante' do: [:d | d cycleWindows: 1].
    a name: #previousWindow label: 'Fenêtre précédente' do: [:d | d cycleWindows: -1].
    a name: #mainMenu label: 'Menu principal' do: [:d | d openMainMenu].
    a name: #rotateSplit label: 'Tourner la découpe' do: [:d | d rotateSplit].
    a name: #menuBar label: 'Menus de l''application' do: [:d | d openMenuBar].
    a name: #launcher label: 'Lanceur' do: [:d | d openLauncher].
    a name: #palette label: 'Commandes' do: [:d | d openPalette].
    #(#('Left' -1 0) #('Right' 1 0) #('Up' 0 -1) #('Down' 0 1)) do: [:t | | dir dx dy |
      dir := t at: 1. dx := t at: 2. dy := t at: 3.
      a name: ('focus' , dir) asSymbol label: 'Fenêtre voisine (' , dir , ')' do: [:d | d focusDirection: dx y: dy].
      a name: ('move' , dir) asSymbol label: 'Déplacer la fenêtre (' , dir , ')' do: [:d | d moveActive: dx * 2 y: dy].
      a name: ('resize' , dir) asSymbol label: 'Redimensionner (' , dir , ')' do: [:d |
        dx ~= 0 ifTrue: [d resizeActive: dx * 2 axis: #horizontal] ifFalse: [d resizeActive: dy axis: #vertical]]].
    ^a
  ]
  Desktop class >> keymap [ ^Keymap shared: #desktop ifAbsent: [self resetKeymap] ]
  Desktop class >> resetKeymap [
    | k |
    k := Keymap shared: #desktop.
    #(#('Ctrl-Q' #quit) #('F1' #help) #('F2' #toggleMode) #('F3' #toggleZoom) #('F4' #closeWindow)
      #('F8' #nextWindow) #('Shift-F8' #previousWindow) #('F10' #mainMenu) #('Alt-M' #mainMenu) #('Alt-R' #rotateSplit)
      #('F9' #menuBar) #('Alt-L' #launcher) #('Alt-X' #palette))
      do: [:p | k bind: (p at: 1) to: (p at: 2)].
    #('Left' 'Right' 'Up' 'Down') do: [:dir |
      k bind: 'Alt-' , dir to: ('focus' , dir) asSymbol.
      k bind: 'Alt-Shift-' , dir to: ('move' , dir) asSymbol.
      k bind: 'Ctrl-Alt-' , dir to: ('resize' , dir) asSymbol].
    ^k
  ]
  "plein écran sur le terminal jusqu'à Ctrl-Q"
  Desktop class >> open [ ^(self on: Screen forTerminal) run ]
  setScreen: aScreen [
    screen := aScreen.
    windows := OrderedCollection new.
    opened := OrderedCollection new.
    tiles := nil.
    mode := #floating.
    zoomed := false.
    quit := false.
    message := ''.
    transcript := DeferredStream on: (WriteStream on: (String new: 256)) desktop: self.
    deferred := SharedQueue new.
    damage := #all.
    seen := 0.
    keys := KeyDispatcher new.
    applications := OrderedCollection new.
    stats := DesktopStats new.
    bounds := aScreen bounds
  ]
  stats [ ^stats ]
  "--- raccourcis : couches du dispatcher (vue focalisée, fenêtre active, bureau)"
  keymap [ ^self class keymap ]
  "applications en cours (93-desktopapps.st)"
  applications [ ^applications ]
  actionNamed: aSymbol [ ^self class actions at: aSymbol ]
  keyDispatcher [ ^keys ]
  "une frappe de caractère (sans Ctrl, Alt ni Super) ne passe par les keymaps que si l'une des
   couches lie des caractères : la frappe ordinaire reste aussi rapide qu'avant"
  needsDispatch: ev [
    | w v |
    ((Key isPrintable: (Key code: ev)) and: [(ev // 33554432) = 0]) ifFalse: [^true].
    keys isPending ifTrue: [^true].
    self keymap bindsPrintable ifTrue: [^true].
    w := self active.
    w isNil ifTrue: [^false].
    w dialog isNil ifFalse: [^false].
    (w hasKeymap and: [w keymap bindsPrintable]) ifTrue: [^true].
    (w application notNil and: [w application keymap bindsPrintable]) ifTrue: [^true].
    v := w knownFocusView.
    ^v notNil and: [v keymap notNil and: [v keymap bindsPrintable]]
  ]
  keyLayers [
    | r w v |
    r := OrderedCollection new.
    w := self active.
    "un dialogue bloque sa fenêtre et son application : seules ses touches et celles du bureau"
    (w notNil and: [w dialog notNil]) ifTrue: [
      v := w dialog.
      v keymap isNil ifFalse: [r add: (KeyLayer keymap: v keymap owner: v)].
      r add: (KeyLayer keymap: self keymap owner: self).
      ^r].
    w notNil ifTrue: [
      v := w knownFocusView.
      (v notNil and: [v keymap notNil]) ifTrue: [r add: (KeyLayer keymap: v keymap owner: v)].
      w hasKeymap ifTrue: [r add: (KeyLayer keymap: w keymap owner: w)].
      w application isNil ifFalse: [r add: (KeyLayer keymap: w application keymap owner: w application)]].
    r add: (KeyLayer keymap: self keymap owner: self).
    ^r
  ]
  "tout redessiner au prochain rafraîchissement (sinon seule la fenêtre active l'est)"
  invalidate [ damage := #all ]
  damage [ ^damage ]
  screen [ ^screen ]
  windows [ ^windows ]
  mode [ ^mode ]
  tiles [ ^tiles ]
  overlay [ ^overlay ]
  message [ ^message ]
  message: aString [
    self isUIProcess ifFalse: [^self defer: [self message: aString]].
    message := aString. damage := #all
  ]

  "--- processus"
  uiProcess [ ^uiProcess ]
  "vrai dans le processus de l'interface (ou si le bureau ne tourne pas : tests)"
  isUIProcess [ ^uiProcess isNil or: [uiProcess == Processor activeProcess] ]
  "aBlock sera exécuté par l'interface, au prochain tour de sa boucle (tout de suite si le bureau
   ne tourne pas : tests)"
  defer: aBlock [
    uiProcess isNil ifTrue: [^aBlock value].
    deferred nextPut: aBlock.
    Terminal wakeUp
  ]
  "exécute aBlock dans l'interface et renvoie sa valeur (directement si on y est déjà)"
  sync: aBlock [
    | done r |
    self isUIProcess ifTrue: [^aBlock value].
    done := Semaphore new.
    self defer: [[r := aBlock value] ensure: [done signal]].
    done wait.
    ^r
  ]
  "exécute les blocs en attente ; une erreur est affichée dans la barre d'état"
  runDeferred [
    | b |
    [(b := deferred tryNext) notNil] whileTrue: [
      damage := #all.
      [b value] on: Error do: [:e | message := 'Erreur : ', e messageText. e return: nil]]
  ]
  isZoomed [ ^zoomed ]
  "quitter ; demande confirmation si une fenêtre a des modifications non enregistrées"
  quit [
    ((windows anySatisfy: [:w | w isDirty]) or: [applications anySatisfy: [:a | a canQuit not]]) ifFalse: [^quit := true].
    self confirm: 'Des fichiers ne sont pas enregistrés. Quitter quand même ?' then: [:ok | ok ifTrue: [quit := true]]
  ]
  isQuitting [ ^quit ]
  "texte écrit sur le Transcript pendant que le bureau tourne"
  transcript [ ^transcript ]
  "zone des fenêtres : sous la barre du haut, au-dessus de la barre d'état"
  area [ ^Rect x: 0 y: 1 width: screen width height: (screen height - 2 max: 1) ]
  active [ ^windows isEmpty ifTrue: [nil] ifFalse: [windows last] ]
  "fenêtres dans l'ordre d'ouverture (barre du haut)"
  opened [ ^opened ]

  "--- fenêtres"
  open: aView title: aString [ ^self sync: [self addWindow: (Window on: aView title: aString)] ]
  addWindow: w [
    | a n fb prev |
    prev := self active.
    w desktop: self.
    a := self area.
    n := windows size.
    fb := Rect x: a x + 2 + (n \\ 8 * 3) y: a y + 1 + (n \\ 8)
      width: ((a width * 3 // 5) max: w minWidth) height: ((a height * 3 // 5) max: w minHeight).
    w floatBounds: (self clampFloat: fb).
    self tileInsert: w after: prev.
    windows add: w.
    opened add: w.
    self activate: w.
    ^w
  ]
  "ferme w, après sa garde éventuelle (confirmation)"
  close: w [
    self isUIProcess ifFalse: [^self sync: [self close: w]].
    (windows includes: w) ifFalse: [^self].
    w closeGuard isNil ifTrue: [^self forceClose: w].
    w closeGuard value: [self forceClose: w]
  ]
  forceClose: w [
    self isUIProcess ifFalse: [^self sync: [self forceClose: w]].
    (windows includes: w) ifFalse: [^self].
    windows remove: w.
    opened remove: w.
    self tileRemove: w.
    w active: false.
    w closed.
    w application isNil ifFalse: [w application appWindowClosed: w].
    windows isEmpty ifTrue: [zoomed := false].
    self activate: self active.
    self relayout.
    self noteForeground
  ]
  closeAll [ windows asArray do: [:w | self close: w] ]
  "met w au premier plan et lui donne le focus"
  activate: w [
    damage := #all.
    windows do: [:x | x active: false].
    w isNil ifTrue: [^self].
    windows remove: w.
    windows add: w.
    w active: true.
    self relayout.
    self noteForeground
  ]
  windowTitled: aString [
    | r |
    windows do: [:w | w title = aString ifTrue: [r := w]].
    ^r
  ]
  cycleWindows: n [
    | i w |
    windows size < 2 ifTrue: [^self].
    n > 0
      ifTrue: [w := windows first]
      ifFalse: [w := windows at: windows size - 1].
    n > 0 ifTrue: [self activate: w] ifFalse: [
      "précédente : la dernière passe en dessous"
      i := windows removeLast. windows addFirst: i. i active: false.
      self activate: windows last]
  ]
  clampFloat: r [
    | a w h |
    a := self area.
    w := (r width max: 12) min: a width.
    h := (r height max: 4) min: a height.
    ^Rect x: ((r x min: a right - w) max: a x) y: ((r y min: a bottom - h) max: a y) width: w height: h
  ]

  "--- disposition"
  relayout [
    | a |
    damage := #all.
    a := self area.
    (zoomed and: [self active notNil]) ifTrue: [^self active bounds: a].
    mode == #tiling
      ifTrue: [tiles isNil ifFalse: [tiles layoutIn: a]]
      ifFalse: [windows do: [:w | w floatBounds: (self clampFloat: w floatBounds). w bounds: w floatBounds]]
  ]
  mode: aSymbol [ mode := aSymbol. zoomed := false. self relayout ]
  toggleMode [ self mode: (mode == #floating ifTrue: [#tiling] ifFalse: [#floating]) ]
  toggleZoom [ zoomed := zoomed not. self relayout ]
  "insère w dans l'arbre à côté de la fenêtre prev (découpe selon sa plus grande dimension)"
  tileInsert: w after: prev [
    | leaf old o split p i |
    leaf := Tile leaf: w.
    tiles isNil ifTrue: [^tiles := leaf].
    old := prev isNil ifTrue: [nil] ifFalse: [tiles leafFor: prev].
    old isNil ifTrue: [old := tiles].
    o := (old rectIn: self area) width >= ((old rectIn: self area) height * 2)
      ifTrue: [#horizontal] ifFalse: [#vertical].
    p := old parent.
    (p notNil and: [p orientation == o]) ifTrue: [
      i := p indexOf: old.
      ^p add: leaf weight: (p weights at: i) at: i + 1].
    split := Tile split: o.
    p isNil
      ifTrue: [tiles := split]
      ifFalse: [i := p indexOf: old. p kids at: i put: split. split parent: p].
    split add: old weight: 1 at: 1.
    split add: leaf weight: 1 at: 2
  ]
  tileRemove: w [
    | leaf p only gp i |
    tiles isNil ifTrue: [^self].
    leaf := tiles leafFor: w.
    leaf isNil ifTrue: [^self].
    p := leaf parent.
    p isNil ifTrue: [^tiles := nil].
    p removeKid: leaf.
    p kids size = 1 ifTrue: [
      only := p kids first.
      gp := p parent.
      gp isNil
        ifTrue: [tiles := only. only parent: nil]
        ifFalse: [i := gp indexOf: p. gp kids at: i put: only. only parent: gp]]
  ]
  "échange deux fenêtres dans le pavage"
  swapTiles: w1 with: w2 [
    | a b |
    a := tiles leafFor: w1. b := tiles leafFor: w2.
    (a isNil or: [b isNil]) ifTrue: [^self].
    a window: w2. b window: w1.
    self relayout
  ]
  "change l'orientation de la découpe qui contient la fenêtre active"
  rotateSplit [
    | leaf |
    leaf := self active isNil ifTrue: [nil] ifFalse: [tiles leafFor: self active].
    (leaf isNil or: [leaf parent isNil]) ifTrue: [^self].
    leaf parent orientation: (leaf parent isHorizontal ifTrue: [#vertical] ifFalse: [#horizontal]).
    self relayout
  ]
  "agrandit (n > 0) ou réduit la fenêtre active le long de l'axe (#horizontal / #vertical)"
  resizeActive: n axis: axis [
    | w leaf t i |
    w := self active.
    w isNil ifTrue: [^self].
    mode == #floating ifTrue: [
      w floatBounds: (self clampFloat: (axis == #horizontal
        ifTrue: [w floatBounds withWidth: w floatBounds width + n]
        ifFalse: [w floatBounds withHeight: w floatBounds height + n])).
      ^self relayout].
    leaf := tiles leafFor: w.
    t := leaf.
    [t parent notNil and: [t parent orientation ~~ axis]] whileTrue: [t := t parent].
    t parent isNil ifTrue: [^self].
    i := t parent indexOf: t.
    self scaleWeightsOf: t parent.
    t parent weights at: i put: ((t parent weights at: i) + n max: 4).
    self relayout
  ]
  "poids = tailles actuelles en cellules (pour des ajustements à la cellule près)"
  scaleWeightsOf: aTile [
    | rs |
    rs := aTile rectsIn: (aTile rectIn: self area).
    1 to: rs size do: [:k |
      aTile weights at: k put: (aTile isHorizontal ifTrue: [(rs at: k) width] ifFalse: [(rs at: k) height])]
  ]
  moveActive: dx y: dy [
    | w n |
    w := self active.
    w isNil ifTrue: [^self].
    mode == #floating ifTrue: [
      w floatBounds: (self clampFloat: (w floatBounds translateX: dx y: dy)).
      ^self relayout].
    n := self neighborOf: w dx: dx dy: dy.
    n isNil ifFalse: [self swapTiles: w with: n]
  ]
  "fenêtre voisine dans la direction (dx, dy), d'après les rectangles affichés"
  neighborOf: w dx: dx dy: dy [
    | b best bestD d r |
    b := w bounds.
    best := nil. bestD := 1000000.
    windows do: [:o |
      o == w ifFalse: [
        r := o bounds.
        d := nil.
        (dx > 0 and: [r x >= (b right - 1)]) ifTrue: [d := r x - b x + ((r y - b y) abs)].
        (dx < 0 and: [r right <= (b x + 1)]) ifTrue: [d := b x - r x + ((r y - b y) abs)].
        (dy > 0 and: [r y >= (b bottom - 1)]) ifTrue: [d := r y - b y + ((r x - b x) abs)].
        (dy < 0 and: [r bottom <= (b y + 1)]) ifTrue: [d := b y - r y + ((r x - b x) abs)].
        (d notNil and: [d < bestD]) ifTrue: [best := o. bestD := d]]].
    ^best
  ]
  focusDirection: dx y: dy [
    | n |
    self active isNil ifTrue: [^self].
    n := self neighborOf: self active dx: dx dy: dy.
    n isNil ifFalse: [self activate: n]
  ]

  "--- menus"
  "--- invite (barre du bas) : aBlock reçoit le texte saisi (rien si annulée)"
  prompt: aLabel initial: aString then: aBlock [
    self openPrompt: (PromptBox label: aLabel initial: aString) then: aBlock
  ]
  "invite masquée (mot de passe)"
  promptSecret: aLabel then: aBlock [
    | p |
    p := PromptBox label: aLabel initial: ''.
    p input masked: true.
    self openPrompt: p then: aBlock
  ]
  "question oui/non : aBlock reçoit true ou false (rien si annulée)"
  confirm: aLabel then: aBlock [ self openPrompt: (PromptBox confirm: aLabel) then: aBlock ]
  "choix d'une touche parmi keys (String) : aBlock reçoit la lettre (minuscule)"
  choose: aLabel keys: keys then: aBlock [ self openPrompt: (PromptBox choose: aLabel keys: keys) then: aBlock ]
  openPrompt: aPromptBox then: aBlock [
    self isUIProcess ifFalse: [^self defer: [self openPrompt: aPromptBox then: aBlock]].
    damage := #all.
    overlay := aPromptBox.
    overlay bounds: (Rect x: 0 y: (screen height - 1 max: 0) width: screen width height: 1).
    overlay onClose: [:answer |
      overlay := nil.
      damage := #all.
      answer isNil ifFalse: [aBlock value: answer]]
  ]
  openMenu: entries atX: x y: y [
    damage := #all.
    overlay := PopupMenu entries: entries.
    overlay fitAtX: x y: y in: screen bounds.
    overlay onClose: [:e | overlay := nil. damage := #all]
  ]
  "menu ≡ (allégé) : lanceur, applications (sous-menu : une initiale choisit), fenêtres ouvertes,
   disposition, zoom, aide, quitter"
  mainMenuEntries [
    | r apps wins |
    r := OrderedCollection new.
    r add: 'Lanceur… (Alt-L)' -> [self openLauncher].
    apps := Desktop tools collect: [:a | a key -> [a value value: self]].
    r add: 'Applications' -> apps asArray.
    wins := OrderedCollection new.
    opened doWithIndex: [:w :i | wins add: i printString , ': ' , w title -> [self activate: w]].
    wins isEmpty ifFalse: [r add: 'Fenêtres' -> wins asArray].
    r add: (mode == #floating ifTrue: ['Pavage (F2)'] ifFalse: ['Fenêtres flottantes (F2)']) -> [self toggleMode].
    self active isNil ifFalse: [
      r add: 'Zoom (F3)' -> [self toggleZoom].
      r add: 'Fermer la fenêtre (F4)' -> [self close: self active]].
    r add: 'Commandes… (Alt-X)' -> [self openPalette].
    r add: 'Aide (F1)' -> [self showHelp].
    r add: 'Quitter (Ctrl-Q)' -> [self quit].
    ^r
  ]
  openMainMenu [ self openMenu: self mainMenuEntries atX: 0 y: 1 ]
  helpText [
    ^'F1 aide   F2 flottant/pavage   F3 zoom   F4 fermer   F10 menu   Ctrl-Q quitter
F6 / Maj-F6 vue suivante   Tab / Maj-Tab vue suivante   F8 / Maj-F8 fenêtre suivante
Alt-flèches : fenêtre voisine   Alt-Maj-flèches : déplacer   Alt-Ctrl-flèches : redimensionner
Alt-R : tourner la découpe (pavage)   clic droit : menu contextuel'
  ]
  showHelp [
    | t |
    t := TextView new.
    t text: self helpText; readOnly: true.
    (self windowTitled: 'Aide') isNil ifTrue: [self open: t title: 'Aide']
  ]

  "--- dessin"
  draw [
    | c t x |
    t := self theme.
    screen hideCursor.
    c := Canvas on: screen.
    "fond : inutile si les fenêtres couvrent toute la zone"
    ((mode == #tiling and: [windows notEmpty]) or: [zoomed and: [windows notEmpty]])
      ifFalse: [c fill: screen bounds code: 32 attr: (Attr fg: 8)].
    self drawTopBarOn: c.
    self drawWindowsOn: c.
    self drawTooltipOn: c.
    self drawToastsOn: c.
    c fill: (Rect x: 0 y: screen height - 1 width: screen width height: 1) attr: t status.
    c text: (message isEmpty ifTrue: [self footerText] ifFalse: [' ', message])
      x: 0 y: screen height - 1 width: screen width attr: t status.
    overlay isNil ifFalse: [overlay drawOn: (c sub: overlay bounds)]
  ]
  "composition : chaque fenêtre (re)dessinée dans son tampon, puis recopiée, de l'arrière vers
   l'avant, dans la zone des fenêtres"
  drawWindowsOn: c [
    | a |
    a := self area.
    (zoomed and: [self active notNil]) ifTrue: [^self composite: self active in: a].
    windows do: [:w | self composite: w in: a]
  ]
  composite: w in: anArea [
    w renderBuffer.
    w compositeOn: screen clip: anArea
  ]
  "dessine et envoie au terminal"
  refresh [
    self drawDamaged.
    Terminal write: screen render.
    Terminal flush
  ]
  "redessine tout, ou seulement la fenêtre active si elle seule a pu changer"
  drawDamaged [
    | w |
    transcript size = seen ifFalse: [seen := transcript size. damage := #all].
    "survol sans changement : rien à redessiner"
    damage == #none ifTrue: [damage := nil. ^self].
    w := self active.
    (damage == #active and: [w notNil and: [overlay isNil]])
      ifTrue: [
        screen hideCursor.
        w renderDirty.
        w compositeOn: screen clip: self area]
      ifFalse: [self draw. w isNil ifFalse: [w takeDirty]].
    damage := nil
  ]

  "--- événements"
  handleEvent: ev [
    (Key isMouse: ev) ifTrue: [^self handleMouse: (MouseEvent from: ev)].
    ^self handleKey: ev
  ]
  handleKey: ev [
    | c alt ctrl shift |
    self hideHoverTip.
    message isEmpty ifFalse: [message := ''. damage := #all].
    overlay notNil ifTrue: [damage := #all. ^overlay handleKey: ev].
    ((Key isMouse: ev) or: [(self needsDispatch: ev) not]) ifFalse: [| r |
      r := keys handle: ev layers: self keyLayers.
      r == #pending ifTrue: [message := keys pendingText. damage := #all. ^true].
      r == #cancelled ifTrue: [message := keys lastMessage ifNil: ['']. damage := #all. ^true].
      r == #handled ifTrue: [
        "une action du bureau peut tout changer ; celle d'une fenêtre ou d'une vue, la fenêtre"
        damage := (keys lastOwner == self or: [damage == #all]) ifTrue: [#all] ifFalse: [#active].
        keys lastMessage isNil ifFalse: [message := keys lastMessage].
        ^true]].
    self active isNil ifTrue: [^false].
    damage isNil ifTrue: [damage := #active].
    ^self active handleKey: ev
  ]
  arrowDx: c [ c = Key left ifTrue: [^-1]. c = Key right ifTrue: [^1]. ^0 ]
  arrowDy: c [ c = Key up ifTrue: [^-1]. c = Key down ifTrue: [^1]. ^0 ]
  "fenêtre affichée sous le point (la plus haute)"
  windowAtX: x y: y [
    (zoomed and: [self active notNil]) ifTrue: [^(self active bounds containsX: x y: y) ifTrue: [self active] ifFalse: [nil]].
    windows size to: 1 by: -1 do: [:i | ((windows at: i) bounds containsX: x y: y) ifTrue: [^windows at: i]].
    ^nil
  ]
  handleMouse: m [
    | w lx ly b |
    (m isMove and: [drag isNil]) ifTrue: [^self hoverMouse: m].
    self hideHoverTip.
    drag notNil ifTrue: [damage := #all. ^self dragMouse: m].
    overlay notNil ifTrue: [
      damage := #all.
      (m isPress and: [(overlay bounds containsX: m x y: m y) not]) ifTrue: [overlay := nil. ^true].
      ^overlay handleMouse: (m translatedX: overlay bounds x negated y: overlay bounds y negated)].
    m y = 0 ifTrue: [damage := #all. ^self topBarMouse: m].
    w := self windowAtX: m x y: m y.
    w isNil ifTrue: [^false].
    w == self active ifFalse: [damage := #all].
    (damage isNil and: [w == self active]) ifTrue: [damage := #active].
    m isWheel ifTrue: [^w handleMouse: (m translatedX: w bounds x negated y: w bounds y negated)].
    lx := m x - w bounds x. ly := m y - w bounds y.
    m isPress ifTrue: [
      w == self active ifFalse: [self activate: w].
      "clic droit : la vue le reçoit d'abord (ex. sélection de l'élément visé), puis le menu"
      m isRight ifTrue: [
        w handleMouse: (m translatedX: w bounds x negated y: w bounds y negated).
        w releaseCapture.
        self openMenu: w menuEntries atX: m x y: m y. ^true].
      (m isLeft and: [w isCloseX: lx y: ly]) ifTrue: [self close: w. ^true].
      (m isLeft and: [w isTitleX: lx y: ly]) ifTrue: [
        drag := Array with: #move with: w with: lx with: ly. ^true].
      (m isLeft and: [mode == #floating and: [zoomed not and: [w isCornerX: lx y: ly]]]) ifTrue: [
        drag := Array with: #resize with: w with: 0 with: 0. ^true].
      (m isLeft and: [mode == #tiling and: [zoomed not and: [w isFrameX: lx y: ly]]]) ifTrue: [
        b := self tileBoundaryAtX: m x y: m y.
        b isNil ifFalse: [drag := Array with: #tile with: (b at: 1) with: (b at: 2) with: 0. ^true]]].
    ^w handleMouse: (m translatedX: w bounds x negated y: w bounds y negated)
  ]
  "--- survol : la vue sous le pointeur (wantsHover) reçoit hoverX:y: une fois le pointeur posé
   (HoverDelay) ; la bulle disparaît dès qu'il quitte la vue, à une touche ou un clic"
  hoverMouse: m [
    | w r |
    damage := #none.
    overlay notNil ifTrue: [^true].
    w := self windowAtX: m x y: m y.
    r := w isNil ifTrue: [nil] ifFalse: [w viewAtWindowX: m x - w bounds x y: m y - w bounds y].
    (r notNil and: [(r at: 1) wantsHover not]) ifTrue: [r := nil].
    (tipView notNil and: [r isNil or: [(r at: 1) ~~ tipView]]) ifTrue: [self hideHoverTip].
    r isNil ifTrue: [hoverPending := nil. ^true].
    self scheduleHover: {w. r at: 1. r at: 2. r at: 3}.
    ^true
  ]
  hideHoverTip [
    tipView isNil ifTrue: [^self].
    tipView hideTip ifTrue: [damage := #all].
    tipView := nil
  ]
  tipView [ ^tipView ]
  scheduleHover: h [
    (uiProcess isNil or: [HoverDelay = 0]) ifTrue: [^self applyHover: h].
    hoverPending := h.
    hoverProc isNil ifTrue: [
      hoverSem := Semaphore new.
      hoverProc := [self hoverLoop] forkAt: uiProcess priority].
    hoverArmed == true ifFalse: [hoverArmed := true. hoverSem signal]
  ]
  "attend que le pointeur reste posé HoverDelay ms, puis l'interface montre la bulle"
  hoverLoop [
    [quit] whileFalse: [| h |
      hoverSem wait.
      [h := hoverPending. (Delay forMilliseconds: HoverDelay) wait. hoverPending == h] whileFalse.
      hoverArmed := false.
      (quit or: [h isNil]) ifFalse: [self defer: [hoverPending == h ifTrue: [self applyHover: h]]]]
  ]
  applyHover: h [
    | v |
    (windows includes: (h at: 1)) ifFalse: [^self].
    v := h at: 2.
    (tipView notNil and: [tipView ~~ v]) ifTrue: [self hideHoverTip].
    (v hoverX: (h at: 3) y: (h at: 4)) ifTrue: [damage := #all].
    tipView := v tip isNil ifTrue: [nil] ifFalse: [v]
  ]
  "frontière du pavage sous le point (bord vertical puis horizontal) : #(tile index)"
  tileBoundaryAtX: x y: y [
    | r a |
    tiles isNil ifTrue: [^nil].
    a := self area.
    r := self boundaryIn: tiles x: x y: y area: a horizontal: true.
    r isNil ifTrue: [r := self boundaryIn: tiles x: x y: y area: a horizontal: false].
    ^r
  ]
  boundaryIn: t x: x y: y area: a horizontal: h [
    | rs r |
    t isLeaf ifTrue: [^nil].
    rs := t rectsIn: (t rectIn: a).
    t isHorizontal = h ifTrue: [
      1 to: rs size - 1 do: [:i |
        (h ifTrue: [((rs at: i) right - 1 = x or: [(rs at: i) right = x]) and: [y between: (rs at: i) y and: (rs at: i) bottom - 1]]
           ifFalse: [((rs at: i) bottom - 1 = y or: [(rs at: i) bottom = y]) and: [x between: (rs at: i) x and: (rs at: i) right - 1]])
          ifTrue: [^Array with: t with: i]]].
    1 to: rs size do: [:i |
      ((rs at: i) containsX: x y: y) ifTrue: [
        r := self boundaryIn: (t kids at: i) x: x y: y area: a horizontal: h.
        r isNil ifFalse: [^r]]].
    ^nil
  ]
  dragMouse: m [
    | kind w r t |
    kind := drag at: 1. w := drag at: 2.
    m isRelease ifTrue: [
      (kind == #move and: [mode == #tiling]) ifTrue: [
        t := self windowAtX: m x y: m y.
        (t notNil and: [t ~~ w]) ifTrue: [self swapTiles: w with: t]].
      drag := nil. ^true].
    m isDrag ifFalse: [^true].
    kind == #move ifTrue: [
      mode == #floating ifTrue: [
        w floatBounds: (self clampFloat: (w floatBounds moveToX: m x - (drag at: 3) y: m y - (drag at: 4))).
        self relayout].
      ^true].
    kind == #resize ifTrue: [
      r := w floatBounds.
      w floatBounds: (self clampFloat: (Rect x: r x y: r y width: m x - r x + 1 height: m y - r y + 1)).
      self relayout.
      ^true].
    kind == #tile ifTrue: [
      t := drag at: 2.
      t moveBoundary: (drag at: 3) to: (t isHorizontal ifTrue: [m x] ifFalse: [m y]) in: (t rectIn: self area).
      self relayout].
    ^true
  ]
  topBarMouse: m [
    m isPress ifFalse: [^true].
    self topBarSegments do: [:s |
      (m x >= (s at: 1) and: [m x < ((s at: 1) + (s at: 2))]) ifTrue: [
        (s at: 3) == #main ifTrue: [self openMainMenu].
        (s at: 3) == #menu ifTrue: [self openAppMenu: (s at: 4)].
        (s at: 3) == #window ifTrue: [self activate: (s at: 4)].
        ^true]].
    ^true
  ]
  "suit la taille du terminal"
  checkResize [
    | w h |
    w := Terminal columns. h := Terminal rows.
    (w = screen width and: [h = screen height]) ifFalse: [
      screen resizeTo: w height: h.
      damage := #all.
      bounds := screen bounds.
      self relayout]
  ]

  "--- boucle principale"
  "traite un événement ; une erreur est affichée dans la barre d'état sans quitter le bureau"
  dispatch: ev [
    [self handleEvent: ev] on: Error do: [:e |
      drag := nil.
      damage := #all.
      message := 'Erreur : ', e messageText.
      e return: false]
  ]
  "traite ev puis, avant de redessiner, les répétitions déjà arrivées du même événement (touche
   maintenue : une rafale = une image ; mouvements de souris : seul le dernier compte) ; au plus
   MaxBatchMicros de traitement d'affilée, pour que l'écran suive quand même. Un autre événement lu
   d'avance attend l'image suivante (pendingEvent) : une suite de touches différentes garde une
   image par touche. Rien n'est lu d'avance après un événement qui fait quitter le bureau (les
   touches suivantes vont au REPL)."
  dispatchPending: first [
    | ev start t next |
    ev := first.
    start := Delay clock.
    [(self isPlainMove: ev) and: [Terminal primInputReady]] whileTrue: [
      next := Terminal primReadEvent.
      (next >= 0 and: [next ~= Key signal and: [self isPlainMove: next]]) ifFalse: [pendingEvent := next. ^self dispatchOne: ev].
      ev := next].
    [self dispatchOne: ev.
     (quit or: [(Delay clock - start) >= MaxBatchMicros or: [Terminal primInputReady not]]) ifTrue: [^self].
     next := Terminal primReadEvent.
     next = ev] whileTrue.
    pendingEvent := next
  ]
  dispatchOne: ev [
    | t |
    t := Delay clock.
    self dispatch: ev.
    stats noteEvent: Delay clock - t
  ]
  isPlainMove: ev [ ^(Key isMouse: ev) and: [(MouseEvent from: ev) isMove] ]
  run [
    | old ev fallback prio slice |
    old := Current.
    Current := self.
    uiProcess := Processor activeProcess.
    prio := uiProcess priority.
    uiProcess priority: Processor userInterruptPriority.
    uiProcess environment at: #interface put: true.
    slice := Processor timeSlice: Processor defaultTimeSlice.
    "SIGINT hors d'une évaluation (kill -INT) : message, puis le bureau continue là où il était"
    fallback := UserInterrupt fallback: [:e | self message: 'Interrupted'. nil].
    "raccourcis de l'utilisateur (~/.st/keys.st), une fois par lancement du bureau"
    (Keymap loadUserBindings) ifNotNil: [:err | message := 'keys.st : ' , err].
    ^[Transcript redirectTo: transcript during: [self loop]]
      ensure: [
        LastStats := stats.
        Current := old.
        UserInterrupt fallback: fallback.
        Processor timeSlice: slice.
        uiProcess environment removeKey: #interface ifAbsent: [nil].
        uiProcess priority: prio.
        uiProcess := nil]
  ]
  loop [
    | key |
    "Ctrl-C est une touche du bureau (copier), pas une interruption"
    key := Smalltalk interruptKey: nil.
    Terminal write: Ansi altScreenOn, Ansi mouseOn, Ansi clearScreen.
    [screen invalidate.
     damage := #all.
     [quit] whileFalse: [| ev t |
       self runDeferred.
       self checkResize.
       t := Delay clock.
       self refresh.
       stats noteFrame: Delay clock - t.
       "un signal (SIGWINCH…) réveille l'attente : on refait un tour (taille relue, redessin)"
       pendingEvent isNil
         ifTrue: [ev := Terminal readEventOrSignal]
         ifFalse: [ev := pendingEvent. pendingEvent := nil].
       ev = Key signal ifFalse: [
         ev < 0 ifTrue: [quit := true] ifFalse: [self dispatchPending: ev]]]]
      ensure: [
        hoverProc isNil ifFalse: [hoverProc terminate. hoverProc := nil].
        Terminal write: Ansi mouseOff, Ansi showCursor, Ansi altScreenOff.
        Terminal flush.
        Smalltalk interruptKey: key]
  ]
]
