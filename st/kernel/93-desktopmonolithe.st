"Noyau : le bureau natif Monolithe (IHM native, étape 8). Au terminal rien ne change ; à l'écran natif
 (Desktop device isNative) le bureau et ses fenêtres notent des décorations que le peintre dessine en
 pixels : cadre des fenêtres (onglet jaune de BeOS, rayures de la fenêtre active, cases du GEM, barre
 de redimensionnement de NeXT), barre des menus du GEM, menus verticaux de NeXT, Dock, icônes du
 bureau, barres de défilement. Menus détachés, menus verticaux (réglage menus), icônes libres ou sur
 une grille (réglage icons), application « Préférences » pour les réglages du thème."

Window extend [
  "à l'écran natif (bureau dont l'écran note les décorations) : onglet, filets, ombre"
  isNativeFrame [ ^desktop notNil and: [desktop screen isDecorating] ]
  nativeLook [ ^self isNativeFrame ]
  "largeur de l'onglet du titre en cellules (à l'écran natif ; au terminal, toute la rangée) :
   cases, rayures et titre en grotesque grasse (≈ une cellule par caractère)"
  tabColumns [
    self isNativeFrame ifFalse: [^bounds width].
    ^((Utf8 columnsOf: self title) + 12 max: 14) min: bounds width
  ]
  "le cadre en pixels (rien au terminal) : onglet du titre, filets d'un pixel autour du contenu
   (calques), barre de redimensionnement"
  decorateFrameOn: c title: caption [
    | tab |
    c isDecorating ifFalse: [^self].
    tab := self tabColumns.
    c decorate: #wtitle rect: (Rect x: 0 y: 0 width: tab height: 1) data: {caption. active. self canZoom}.
    c height > 2 ifTrue: [
      c decorate: #wedge rect: (Rect x: 0 y: 1 width: 1 height: c height - 2) data: {#left. active}.
      c decorate: #wedge rect: (Rect x: c width - 1 y: 1 width: 1 height: c height - 2) data: {#right. active}.
      tab < c width ifTrue: [c decorate: #wedge rect: (Rect x: tab y: 1 width: c width - tab height: 1) data: {#top. active}]].
    c height > 1 ifTrue: [c decorate: #wframe rect: (Rect x: 0 y: c height - 1 width: c width height: 1) data: {#bottom. active}]
  ]
  "à l'écran natif, la colonne de gauche du cadre prend le fond de sa voisine (marge du contenu :
   une sélection va jusqu'au filet)"
  padFrameOn: c [
    | scr x0 y0 |
    c isDecorating ifFalse: [^self].
    scr := c screen. x0 := c originX. y0 := c originY.
    1 to: c height - 2 do: [:y |
      (scr bounds containsX: x0 + 1 y: y0 + y) ifTrue: [
        c atX: 0 y: y put: 32 attr: (scr attrAtX: x0 + 1 y: y0 + y)]]
  ]
  canZoom [ ^bounds width >= 12 ]
  "case plein écran : à l'écran natif seulement, au bout de l'onglet (le terminal n'a que la fermeture)"
  isZoomX: x y: y [
    | t |
    (y = 0 and: [self canZoom and: [buffer notNil and: [buffer isDecorating]]]) ifFalse: [^false].
    t := self tabColumns.
    ^x >= (t - 3) and: [x < t]
  ]
]

"une icône du bureau : image (Icons), nom, ce qu'elle ouvre (nom d'application, nil : corbeille),
 place en cellules"
Object subclass: DeskIcon [
  | icon label target column row |
  DeskIcon class >> icon: i label: l target: t [ ^self basicNew setIcon: i label: l target: t ]
  setIcon: i label: l target: t [ icon := i. label := l. target := t. column := 0. row := 0 ]
  icon [ ^icon ]
  label [ ^label ]
  target [ ^target ]
  column [ ^column ]
  row [ ^row ]
  moveToX: ax y: ay [ column := ax. row := ay ]
  DeskIcon class >> width [ ^10 ]
  DeskIcon class >> height [ ^3 ]
  bounds [ ^Rect x: column y: row width: self class width height: self class height ]
  printOn: aStream [ aStream nextPutAll: 'DeskIcon('; nextPutAll: label; nextPut: $) ]
]

"un menu détaché : une fenêtre qui garde les entrées d'un menu de l'application (relues à chaque
 dessin : elles suivent l'état des actions)"
View subclass: TornMenu [
  | source selection |
  TornMenu class >> on: aBlock [ ^self new setSource: aBlock ]
  setSource: aBlock [ source := aBlock. selection := 1 ]
  entries [ ^source value asArray ]
  canFocus [ ^true ]
  preferredHeight [ ^self entries size max: 1 ]
  selection [ ^selection ]
  drawOn: c [
    | t es |
    t := self theme.
    es := self entries.
    c fill: c bounds attr: t menu.
    es doWithIndex: [:e :i | | a |
      a := (i = selection and: [self hasFocus]) ifTrue: [t menuSelected] ifFalse: [t menu].
      (e value == #disabled and: [a == t menu]) ifTrue: [a := Attr fg: 8 bg: 7].
      e value == #separator
        ifTrue: [c text: (String new: c width withAll: $-) x: 0 y: i - 1 width: c width attr: (Attr fg: 8 bg: 7)]
        ifFalse: [c text: ' ' , e key x: 0 y: i - 1 width: c width attr: a]].
    c isDecorating ifFalse: [^self].
    c decorate: #menu rect: (Rect x: 0 y: -1 width: c width height: c height + 2) data: {
      ((1 to: es size) collect: [:i | | e | e := es at: i. {e key. e value == #disabled ifTrue: [#disabled] ifFalse: [e value == #separator ifTrue: [#sep] ifFalse: [#item]]. i = selection and: [self hasFocus]}]) asArray.
      false. false}
  ]
  run: i [
    | e |
    e := self entries.
    (i between: 1 and: e size) ifFalse: [^false].
    selection := i.
    self invalidate.
    ((e at: i) value == #disabled or: [(e at: i) value == #separator]) ifFalse: [(e at: i) value value].
    ^true
  ]
  handleKey: ev [
    | c es |
    c := Key code: ev.
    es := self entries.
    c = Key up ifTrue: [selection := selection - 1 max: 1. self invalidate. ^true].
    c = Key down ifTrue: [selection := selection + 1 min: es size. self invalidate. ^true].
    c = Key enter ifTrue: [^self run: selection].
    ((Key isPlain: ev) and: [c > 32 and: [c < 127]]) ifTrue: [
      es doWithIndex: [:e :i | (e key notEmpty and: [(e key at: 1) value = c]) ifTrue: [^self run: i]]].
    ^false
  ]
  handleMouse: m [ (m isRelease and: [m x between: 0 and: bounds width - 1]) ifTrue: [^self run: m y + 1]. ^true ]
]

Desktop extend [
  "--- réglages de l'écran natif"
  isNative [ ^device notNil and: [device isNative] ]
  uiSettings [ ^self isNative ifTrue: [device settings] ifFalse: [nil] ]
  "#bar (barre du GEM), #vertical (menus de NeXT) ou #both ; le terminal n'a que la barre"
  menuStyle [ ^self isNative ifTrue: [self uiSettings menus] ifFalse: [#bar] ]
  "fond du bureau : à l'écran natif, le fond 8 que le thème peint aux couleurs du bureau"
  deskAttr [ ^screen isDecorating ifTrue: [Attr fg: 8 bg: 8] ifFalse: [Attr fg: 8] ]
  "applique des réglages (application Préférences) : thème, côté des barres de défilement"
  applyUiSettings: aUiSettings [
    self isCompositor ifFalse: [^self syncUI: [self applyUiSettings: aUiSettings]].
    Theme current scrollSide: aUiSettings scrollSide.
    self isNative ifTrue: [device useSettings: aUiSettings. self alignIconsIfGrid].
    windows do: [:w | w invalidate].
    self relayout.
    damage := #all.
    "les applications qui dessinent ailleurs (dans leur VM) suivent"
    applications do: [:a | a uiSettingsChanged: aUiSettings]
  ]

  "--- barre des menus du GEM : logo, application, ses menus (titre du menu ouvert inversé), puis à
   droite la zone d'état de BeOS (domaine et processus, jauge de mémoire, date)"
  decorateTopBarOn: c [
    | limit segs open |
    limit := screen width - 10.
    open := self propertyAt: #barMenu.
    (open notNil and: [overlay ~~ open first]) ifTrue: [open := nil].
    segs := (self topBarSegments select: [:s | (s at: 1) < limit]) collect: [:s |
      {s at: 1. (s at: 2) min: limit - (s at: 1). s at: 3. s at: 5.
        ((s at: 3) == #window and: [(s at: 4) isActive]) or: [(s at: 3) == #menu and: [open notNil and: [(s at: 4) = open last]]]}].
    c decorate: #menubar rect: (Rect x: 0 y: 0 width: screen width height: 1) data: {segs asArray. self statusItems}
  ]
  "zone d'état : des éléments {texte} ou {texte. jauge (‰). texte} ; relue une fois par minute (la
   barre peinte en morceaux et peinte en entier reste la même dans la minute)"
  statusItems [
    | d key cache |
    d := DateTime now.
    key := {d day. d hour. d minute}.
    cache := self propertyAt: #statusItems.
    (cache notNil and: [cache first = key]) ifTrue: [^cache last].
    cache := {key. self statusItemsAt: d}.
    self propertyAt: #statusItems put: cache.
    ^cache last
  ]
  statusItemsAt: d [
    | stats live max vat n days months |
    stats := Smalltalk gcStats.
    "occupé de l'ancien tas (sa taille moins le libre : à jour sans attendre la fin d'un cycle)"
    live := ((stats at: #heapBytes ifAbsent: [0]) - (stats at: #freeBytes ifAbsent: [0]) max: 0) // 1048576.
    max := (stats at: #heapMaxBytes ifAbsent: [0]) // 1048576 max: 1.
    vat := Processor activeProcess vat.
    n := Process allProcesses size.
    days := #('lun.' 'mar.' 'mer.' 'jeu.' 'ven.' 'sam.' 'dim.').
    months := #('janv.' 'févr.' 'mars' 'avr.' 'mai' 'juin' 'juil.' 'août' 'sept.' 'oct.' 'nov.' 'déc.').
    ^{{(I18n ui: 'vat ') , (vat isNil ifTrue: [I18n ui: 'hôte'] ifFalse: [vat name asString]) , ' · ' , n printString , (I18n ui: ' processus')}.
      {(I18n ui: 'Mém'). live * 1000 // max min: 1000. live printString , '/' , max printString , ' Mo'}.
      {(days at: d dayOfWeek) , ' ' , d day printString , ' ' , (months at: d month) , ' ' , d hour printString , ':' , (d minute < 10 ifTrue: ['0'] ifFalse: ['']) , d minute printString}}
  ]
  "menus de la barre : ceux de l'application, puis à l'écran natif Fenêtre et Aide du bureau"
  barMenusOf: app [
    | r |
    r := app menuBar asOrderedCollection.
    self isNative ifFalse: [^r asArray].
    #('Fenêtre' 'Aide') do: [:n | (r includes: n) ifFalse: [r add: n]].
    ^r asArray
  ]
  "entrées du menu aName : celles de l'application, puis (écran natif) celles du bureau pour Fenêtre
   et Aide, après un trait"
  menuEntriesFor: aName of: app [
    | es extra |
    es := (app menuBar includes: aName) ifTrue: [app menuEntriesFor: aName] ifFalse: [#()].
    self isNative ifFalse: [^es].
    extra := aName = 'Fenêtre'
      ifTrue: [self windowMenuEntries]
      ifFalse: [aName = 'Aide' ifTrue: [self helpMenuEntries] ifFalse: [#()]].
    extra isEmpty ifTrue: [^es].
    ^es isEmpty ifTrue: [extra] ifFalse: [es asArray , {'' -> #separator} , extra]
  ]
  windowMenuEntries [
    | r |
    r := OrderedCollection new.
    r add: (I18n ui: (mode == #floating ifTrue: ['Paver (F2)'] ifFalse: ['Fenêtres flottantes (F2)'])) -> [self toggleMode].
    self active isNil ifFalse: [
      r add: (I18n ui: 'Plein écran (F3)') -> [self toggleZoom].
      r add: (I18n ui: 'Fermer la fenêtre (F4)') -> [self close: self active]].
    opened size > 1 ifTrue: [r add: (I18n ui: 'Fenêtre suivante (F8)') -> [self cycleWindows: 1]].
    ^r asArray
  ]
  helpMenuEntries [
    ^{(I18n ui: 'Aide (F1)') -> [self showHelp].
      (I18n ui: 'Tutoriels (Shift-F1)') -> [self showTutorials].
      (I18n ui: 'Commandes… (Alt-X)') -> [self openPalette]}
  ]
  "menus verticaux de NeXT : les menus de l'application, chacun en sous-menu, sous un titre ;
   un sous-menu s'ouvre à droite de son parent (cascade)"
  openVerticalMenu [
    | app |
    self isCompositor ifFalse: [^self deferUI: [self openVerticalMenu]].
    app := self activeApplication.
    app isNil ifTrue: [^self openMainMenu].
    self openMenu: ((self barMenusOf: app) collect: [:n | (I18n ui: n) -> (self tearOffEntries: (self menuEntriesFor: n of: app) named: n for: app) asArray]) asArray
        , {(I18n ui: 'Quitter (Ctrl-Q)') -> [self quit]}
      atX: 0 y: 1.
    overlay style: #vertical title: app appName
  ]
  "à l'écran natif, chaque menu finit par « Détacher » (l'initiale » ne cache aucune entrée)"
  tearOffEntries: entries named: aName for: app [
    self isNative ifFalse: [^entries].
    ^entries asArray , {'' -> #separator. (I18n ui: '» Détacher') -> [self tearOff: aName for: app]}
  ]
  tearOff: aName for: app [
    | w es |
    es := [self menuEntriesFor: aName of: app].
    w := self open: (TornMenu on: es) title: (I18n ui: aName).
    w floatBounds: (self clampFloat: (Rect x: 2 y: 2
      width: (es value inject: 12 into: [:m :e | m max: (Utf8 columnsOf: e key) + 4])
      height: es value size + 2)).
    self relayout.
    ^w
  ]

  "--- Dock (barre du bas) : le lanceur, puis une tuile par fenêtre ; le message à droite"
  Desktop class >> iconForAppNamed: aString [
    #(#('Shell' #shell) #('Workspace' #workspace) #('Navigateur' #browser) #('Transcript' #transcript)
      #('Inspecteur' #inspector) #('Débogueur' #debugger) #('Objets' #objects) #('Conteneurs' #worlds)
      #('Lanceur' #logo)) do: [:e | (aString startsWith: e first) ifTrue: [^e last]].
    ^#application
  ]
  dockTiles [
    | r x add limit |
    r := OrderedCollection new.
    x := 0. limit := screen width - 16.
    add := [:icon :label :obj :act | | w |
      w := ((Utf8 columnsOf: label) + 4 max: 8) min: 20.
      x + w <= limit ifTrue: [r add: {x. w. icon. label. act. obj}. x := x + w]].
    add value: #logo value: (I18n ui: 'Lanceur') value: #launcher value: false.
    opened do: [:w | | app |
      app := w application.
      add value: (self class iconForAppNamed: (app isNil ifTrue: [w title] ifFalse: [app appName])) value: w title value: w value: w isActive].
    ^r
  ]
  drawDockOn: c [
    | tiles row |
    tiles := self dockTiles.
    row := screen height - 1.
    tiles do: [:t | c text: ' ' , (t at: 4) x: (t at: 1) y: row width: (t at: 2) attr: self theme status].
    c decorate: #dock rect: (Rect x: 0 y: row width: screen width height: 1)
      data: {(tiles collect: [:t | {t at: 1. t at: 2. t at: 3. t at: 4. t at: 5}]) asArray. message}
  ]
  dockMouse: m [
    | t |
    m isPress ifFalse: [^true].
    t := self dockTiles detect: [:e | m x >= (e at: 1) and: [m x < ((e at: 1) + (e at: 2))]] ifNone: [nil].
    t isNil ifTrue: [^true].
    damage := #all.
    (t at: 6) == #launcher ifTrue: [^self openLauncher].
    m isRight ifTrue: [
      ^self openMenu: {(I18n ui: 'Plein écran') -> [self activate: (t at: 6). self toggleZoom]. (I18n ui: 'Fermer') -> [self close: (t at: 6)]}
        atX: (t at: 1) y: screen height - 4].
    self activate: (t at: 6).
    ^true
  ]

  "--- icônes du bureau"
  Desktop class >> defaultDeskIcons [
    ^#(#(#shell 'Shell' 'Shell') #(#workspace 'Workspace' 'Workspace') #(#browser 'Classes' 'Navigateur de classes')
       #(#objects 'Objets' 'Objets (base)') #(#worlds 'Conteneurs' 'Conteneurs') #(#trash 'Corbeille' nil))
  ]
  deskIcons [
    | icons |
    icons := self propertyAt: #deskIcons.
    icons isNil ifTrue: [
      icons := self class defaultDeskIcons collect: [:e | DeskIcon icon: e first label: (e at: 2) target: (e at: 3)].
      self propertyAt: #deskIcons put: icons.
      self alignIcons].
    ^icons
  ]
  showsDeskIcons [ ^screen isDecorating and: [mode == #floating and: [zoomed not]] ]
  deskIconAtX: x y: y [
    self showsDeskIcons ifFalse: [^nil].
    ^self deskIcons reverse detect: [:i | i bounds containsX: x y: y] ifNone: [nil]
  ]
  drawDeskIconsOn: c [
    | sel |
    self showsDeskIcons ifFalse: [^self].
    sel := self propertyAt: #deskSelected.
    self deskIcons do: [:i | | t |
      t := i label.
      c text: t x: i column + (DeskIcon width - (Utf8 columnsOf: t) // 2 max: 0) y: i row + 2 width: ((Utf8 columnsOf: t) min: DeskIcon width) attr: self deskAttr.
      c decorate: #deskicon rect: i bounds data: {i icon. t. i == sel}]
  ]
  "grille : colonnes de 11 cellules depuis la droite de la zone, rangées de 4"
  gridSlots [
    | a r |
    a := self area.
    r := OrderedCollection new.
    a right - DeskIcon width - 1 to: a left by: -11 do: [:x |
      a top + 1 to: a bottom - DeskIcon height by: 4 do: [:y | r add: {x. y}]].
    ^r
  ]
  "range les icônes sur la grille, dans leur ordre (commande « Aligner les icônes »)"
  alignIcons [
    | slots |
    slots := self gridSlots.
    self deskIcons doWithIndex: [:i :k | | p |
      p := k <= slots size ifTrue: [slots at: k] ifFalse: [slots isEmpty ifTrue: [#(0 1)] ifFalse: [slots last]].
      i moveToX: p first y: p last].
    damage := #all
  ]
  alignIconsIfGrid [ (self isNative and: [self uiSettings icons == #grid]) ifTrue: [self alignIcons] ]
  "icône lâchée : posée là (libre), ou sur la case libre de la grille la plus proche"
  dropIcon: anIcon [
    | slots free best |
    (self isNative and: [self uiSettings icons == #grid]) ifFalse: [^self].
    slots := self gridSlots.
    free := slots reject: [:p | self deskIcons anySatisfy: [:o | o ~~ anIcon and: [o column = p first and: [o row = p last]]]].
    free isEmpty ifTrue: [^self].
    best := free inject: free first into: [:b :p |
      ((p first - anIcon column) abs + ((p last - anIcon row) abs * 2)) < ((b first - anIcon column) abs + ((b last - anIcon row) abs * 2)) ifTrue: [p] ifFalse: [b]].
    anIcon moveToX: best first y: best last
  ]
  deskMouse: m [
    | i |
    m isPress ifFalse: [^false].
    damage := #all.
    m isRight ifTrue: [
      ^self openMenu: {(I18n ui: 'Aligner les icônes') -> [self alignIcons]. (I18n ui: 'Préférences…') -> [self launch: 'Préférences']} atX: m x y: m y].
    i := self deskIconAtX: m x y: m y.
    self propertyAt: #deskSelected put: i.
    i isNil ifTrue: [^true].
    drag := {#icon. i. m x - i column. m y - i row. false}.
    ^true
  ]
  "glisser une icône ; un clic sans glisser l'ouvre"
  dragIcon: m [
    | i a |
    i := drag at: 2.
    m isRelease ifTrue: [
      drag := nil.
      ^(self propertyAt: #iconMoved) == true
        ifTrue: [self propertyAt: #iconMoved put: false. self dropIcon: i. true]
        ifFalse: [self openDeskIcon: i. true]].
    m isDrag ifFalse: [^true].
    a := self area.
    i moveToX: ((m x - (drag at: 3) max: a left) min: a right - DeskIcon width) y: ((m y - (drag at: 4) max: a top) min: a bottom - DeskIcon height).
    self propertyAt: #iconMoved put: true.
    ^true
  ]
  openDeskIcon: anIcon [
    anIcon target isNil ifTrue: [^message := I18n ui: 'La corbeille est vide'].
    ^self launch: anIcon target
  ]
]

"Préférences de l'IHM native : variante, bureau, côté des barres de défilement, menus, icônes,
 échelle, taille du code ; appliquées tout de suite au bureau, écrites dans ~/.st/ui-settings"
Application subclass: PreferencesTool [
  | settings window choices |
  PreferencesTool class >> appName [ ^'Préférences' ]
  PreferencesTool class >> appDescription [ ^'thème Monolithe : variante, bureau, menus, échelle' ]
  PreferencesTool class >> appCategory [ ^'Système' ]
  PreferencesTool class >> isSingleInstance [ ^true ]
  "{libellé. clé. valeurs. textes}"
  PreferencesTool class >> rows [
    ^{{'Thème'. 'theme'. UiSettings themes. #('Platine' 'Nuit')}.
      {'Variante'. 'variant'. UiSettings variants. #('Platine' 'Nuit' 'GEM 1 bit')}.
      {'Bureau'. 'desk'. UiSettings desks. #('gris' 'vert' 'ardoise')}.
      {'Défilement'. 'scrollSide'. UiSettings scrollSides. #('à droite' 'à gauche')}.
      {'Menus'. 'menus'. UiSettings menuModes. #('barre et verticaux' 'barre du GEM' 'verticaux de NeXT')}.
      {'Icônes'. 'icons'. UiSettings iconModes. #('sur une grille' 'libres')}.
      {'Échelle'. 'scale'. UiSettings scales collect: [:e | e first]. UiSettings scales collect: [:e | e first]}.
      {'Code'. 'codeSize'. #('10' '11' '12' '13' '14' '16' '18' '20'). #('10' '11' '12' '13' '14' '16' '18' '20')}}
  ]
  settings [ ^settings ]
  choices [ ^choices ]
  start [
    | v buttons |
    settings := (desktop uiSettings ifNil: [UiSettings load]) copy.
    choices := Dictionary new.
    v := Vertical new.
    self class rows do: [:row | | r radio current values |
      values := row at: 3.
      radio := RadioSet options: (row at: 4).
      current := settings perform: (row at: 2) asSymbol.
      current isNil ifTrue: [current := #none].
      (row at: 2) = 'scale' ifTrue: [current := (UiSettings scales detect: [:e | e last = current]) first].
      (row at: 2) = 'codeSize' ifTrue: [current := current printString].
      radio select: ((values indexOf: current) max: 1).
      radio on: #changed do: [:m | self choose: (values at: radio selected) for: (row at: 2)].
      choices at: (row at: 2) put: radio.
      r := Horizontal new.
      r gap: 1.
      r add: (Label text: (row at: 1)) size: (Constraint fixed: 12).
      r add: radio size: (Constraint fr: 1).
      v add: r size: (Constraint fixed: (row at: 4) size + 1)].
    buttons := Horizontal new.
    buttons gap: 1.
    buttons add: (Button label: 'Enregistrer' do: [self saveSettings]) size: (Constraint fixed: 14).
    buttons add: (Button label: 'Défauts' do: [self useDefaults]) size: (Constraint fixed: 12).
    v add: buttons size: (Constraint fixed: 1).
    window := self open: (ScrollView on: v) title: 'Préférences'.
    window floatBounds: (Rect x: 4 y: 2 width: 52 height: (desktop area height - 2 min: 40)).
    desktop relayout
  ]
  "un choix : appliqué tout de suite (les valeurs écrites passent par le lecteur du fichier) ; un
   thème change d'un coup la variante, les menus et le fond, et les choix montrés suivent"
  choose: aValue for: key [
    | text before |
    text := aValue isString ifTrue: [aValue] ifFalse: [aValue asString].
    key = 'theme' ifTrue: [
      before := settings copy.
      settings theme: aValue.
      settings = before ifTrue: [^self].
      self showChoices.
      ^desktop applyUiSettings: settings copy].
    (settings copy set: key to: text; yourself) = settings ifTrue: [^self].
    settings set: key to: text.
    self showChoices.
    desktop applyUiSettings: settings copy
  ]
  "les choix montrés d'après les réglages (sans renvoyer d'événement : select: ne prévient pas)"
  showChoices [
    self class rows do: [:row | | radio current values |
      radio := choices at: (row at: 2) ifAbsent: [nil].
      radio isNil ifFalse: [
        values := row at: 3.
        current := settings perform: (row at: 2) asSymbol.
        (row at: 2) = 'scale' ifTrue: [current := (UiSettings scales detect: [:e | e last = current]) first].
        (row at: 2) = 'codeSize' ifTrue: [current := current printString].
        (values includes: current) ifTrue: [radio select: (values indexOf: current)]]]
  ]
  saveSettings [
    desktop message: (settings save
      ifTrue: [I18n ui: 'Préférences enregistrées']
      ifFalse: [I18n ui: 'Préférences : pas de répertoire où les écrire'])
  ]
  useDefaults [
    settings := UiSettings new.
    desktop applyUiSettings: settings copy.
    desktop close: window
  ]
]

Eval [ Application register: PreferencesTool ]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Application Array Attr Button Constraint DateTime Desktop Dictionary Horizontal I18n Key Label
  Object OrderedCollection Process Processor RadioSet Rect ScrollView Smalltalk String Theme UiSettings Utf8
  Vertical View Window"
