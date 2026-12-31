"Noyau : fenêtres et bureau. Le bureau occupe tout l'écran : barre du haut (menu ≡ et liste des
 fenêtres), zone des fenêtres, barre d'état. Deux dispositions basculables à chaud (F2) :
 #floating (fenêtres superposées, déplaçables, redimensionnables) et #tiling (pavage par un arbre de
 découpes façon i3). L'arbre est toujours tenu à jour ; chaque fenêtre garde sa géométrie flottante.
 Les fenêtres ont des bornes absolues (écran) et pas de parent."

Terminal class extend [
  "écrit directement sur le terminal, même si le Transcript est redirigé"
  write: aString [ self primPutString: aString ]
]

"L'écran où tourne le bureau : le terminal (TerminalDevice, ce que faisait le bureau avant) ou une
 fenêtre native (NativeCellDevice, 93-desktopnative.st). Taille en cellules, événements codés comme
 ceux du terminal (Key, MouseEvent en cellules), envoi d'une image de l'écran de cellules."
Object subclass: TerminalDevice [
  | terminal |
  TerminalDevice class >> new [ ^self basicNew setTerminal: Terminal ]
  setTerminal: t [ terminal := t ]
  columns [ ^terminal columns ]
  rows [ ^terminal rows ]
  inputReady [ ^terminal primInputReady ]
  readEvent [ ^terminal primReadEvent ]
  readEventOrSignal [ ^terminal readEventOrSignal ]
  wakeUp [ terminal wakeUp ]
  isNative [ ^false ]
  enter [ terminal write: Ansi altScreenOn, Ansi mouseOn, Ansi clearScreen ]
  present: aScreen [ terminal write: aScreen render. terminal flush ]
  leave [ terminal write: Ansi mouseOff, Ansi showCursor, Ansi altScreenOff. terminal flush ]
]

View subclass: Window [
  | title content floatBounds focusView capture onKey onClose active desktop menuBlock closeGuard dirtyBlock keymap actions application buffer bufferCanvas needsFull minimized |
  Window class >> on: aView title: aString [ ^self new setContent: aView title: aString ]
  setContent: aView title: aString [
    content := aView.
    content parent: self.
    title := aString.
    active := false.
    floatBounds := Rect x: 0 y: 0 width: 40 height: 12
  ]
  title [
    I18n locale == #fr ifTrue: [^title].
    ^(self propertyAt: #uiTitle) isNil ifTrue: [title] ifFalse: [I18n ui: title]
  ]
  title: aString [ title := aString. self propertyAt: #uiTitle put: nil ]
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
  "le contenu va de la colonne 1 à l'avant-dernière ; à l'écran natif, jusqu'au bord droit (un
   filet d'un pixel, pas une colonne de cadre : 93-desktopmonolithe.st)"
  layout [ content bounds: (Rect x: 0 y: 0 width: (bounds width - 1 - self rightFrame max: 0) height: (bounds height - 2 max: 0)) ]
  rightFrame [ ^self isNativeFrame ifTrue: [0] ifFalse: [1] ]
  drawChildrenOn: aCanvas [
    | inner p |
    inner := aCanvas sub: (Rect x: 1 y: 1 width: aCanvas width - 1 - self rightFrame height: aCanvas height - 2).
    content drawOn: (inner sub: content bounds).
    "avec un dialogue, la surimpression est dessinée au-dessus de lui (drawDialogOn:)"
    p := self popup.
    (p notNil and: [self dialog isNil]) ifTrue: [p drawOn: (inner sub: p bounds)]
  ]
  "--- surimpression d'un composant (liste d'une ComboBox, calendrier d'un DatePicker, palette ;
   épique #504) : une vue posée au-dessus du contenu, à ses coordonnées, dessinée après lui ; elle
   reçoit la souris d'abord, un appui ailleurs la ferme. Les touches restent à la vue focalisée :
   le composant propriétaire les transmet. Fermée aussi quand le focus quitte le propriétaire."
  popup [ ^self propertyAt: #popup ]
  popupOwner [ ^self propertyAt: #popupOwner ]
  "place aView sous aWidget (au-dessus s'il n'y a pas la place), au moins aussi large que lui"
  openPopup: aView for: aWidget [
    | ox oy w h cw ch |
    self closePopup.
    cw := content bounds width. ch := content bounds height.
    ox := aWidget absoluteX - bounds x - self contentX.
    oy := aWidget absoluteY - bounds y - self contentY.
    w := ((aView preferredWidth ifNil: [aWidget width]) max: aWidget width) min: cw.
    h := (aView preferredHeight ifNil: [6]) min: ch.
    ox := (ox min: cw - w) max: 0.
    oy := (oy + aWidget height + h <= ch or: [oy < h])
      ifTrue: [(oy + aWidget height) min: (ch - h max: 0)]
      ifFalse: [oy - h].
    aView parent: self.
    aView bounds: (Rect x: ox y: oy width: w height: h).
    self propertyAt: #popup put: aView.
    self propertyAt: #popupOwner put: aWidget.
    needsFull := true.
    ^aView
  ]
  "un appui (m en coordonnées de la fenêtre) hors de la surimpression et de son propriétaire la
   ferme ; dans la surimpression : rend la vue qui le reçoit et le point local, sinon nil"
  popupMouse: m [
    | p o ox oy |
    p := self popup.
    p isNil ifTrue: [^nil].
    (p bounds containsX: m x - self contentX y: m y - self contentY) ifTrue: [ | v |
      v := p viewAtX: m x - self contentX - p bounds x y: m y - self contentY - p bounds y.
      ^{v. m translatedX: bounds x - v absoluteX y: bounds y - v absoluteY}].
    m isPress ifTrue: [
      o := self popupOwner.
      ox := m x + bounds x. oy := m y + bounds y.
      (o notNil and: [ox >= o absoluteX and: [ox < (o absoluteX + o width) and: [oy >= o absoluteY and: [oy < (o absoluteY + o height)]]]])
        ifFalse: [self closePopup]].
    ^nil
  ]
  closePopup [
    | p o |
    p := self popup.
    p isNil ifTrue: [^false].
    o := self popupOwner.
    self propertyAt: #popup put: nil.
    self propertyAt: #popupOwner put: nil.
    p parent: nil.
    needsFull := true.
    (o notNil and: [o respondsTo: #popupClosed]) ifTrue: [o popupClosed].
    ^true
  ]
  "--- processus de l'application : le code des vues y est exécuté (mise en page, focus,
   événements) ; sans processus (ou si on y est déjà) : tout de suite"
  isAsync [ ^application notNil and: [application isAsync and: [application process ~~ Processor activeProcess]] ]
  inApp: aBlock [ ^self isAsync ifTrue: [application post: aBlock] ifFalse: [aBlock value] ]
  "le bureau fixe les bornes ; la mise en page des vues est faite par l'application"
  bounds: aRect [
    bounds := aRect.
    self isAsync ifTrue: [^application post: [self layout. needsFull := true]].
    self layout
  ]

  "--- focus"
  isActive [ ^active ]
  active: aBoolean [
    active := aBoolean.
    self isAsync ifTrue: [^application post: [self focusView isNil ifFalse: [focusView focused: aBoolean]. needsFull := true]].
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
    (self popupOwner notNil and: [self popupOwner ~~ aView]) ifTrue: [self closePopup].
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
    | t frame titleAttr caption |
    t := self theme.
    frame := active ifTrue: [t borderFocus] ifFalse: [t border].
    titleAttr := active ifTrue: [t titleFocus] ifFalse: [t title].
    "le contenu recouvre tout l'intérieur : seul le cadre est dessiné ici"
    c box: c bounds style: (active ifTrue: [#double] ifFalse: [#single]) attr: frame.
    caption := self title.
    caption isEmpty ifFalse: [
      c text: ' ', caption, ' ' x: 2 y: 0 width: ((Utf8 columnsOf: caption) + 2 min: c width - 6) attr: titleAttr].
    c width >= 8 ifTrue: [c text: '×' x: c width - 3 y: 0 attr: frame].
    self drawChildrenOn: c.
    self padFrameOn: c.
    self decorateFrameOn: c title: caption.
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
    self hasBufferOfSize ifFalse: [
      buffer := Screen width: (bounds width max: 1) height: (bounds height max: 1).
      (desktop notNil and: [desktop screen isDecorating]) ifTrue: [buffer collectDecorations]].
    buffer hideCursor.
    needsFull := false.
    "tout est redessiné : les vues marquées aussi"
    self takeDirty.
    self drawOn: (self bufferCanvas sub: bounds)
  ]
  "à redessiner : une vue marquée (invalidate) ou toute la fenêtre (needsFull)"
  hasDamage [
    | d |
    needsFull == true ifTrue: [^true].
    d := self propertyAt: #dirty.
    ^d notNil and: [d notEmpty]
  ]
  "ne redessine que les vues marquées si possible (partialRedraw), sinon toute la fenêtre"
  renderDirty [
    (needsFull ~~ true and: [self partialRedraw and: [self hasBufferOfSize and: [self drawDirtyOn: self bufferCanvas]]])
      ifFalse: [self renderBuffer].
    needsFull := false
  ]
  "recopie le tampon sur l'écran, dans clip ; curseur de la fenêtre active"
  compositeOn: aScreen clip: aRect [
    "tampon pas encore à la taille de la fenêtre (application occupée) : le reste en blanc ; à l'écran
     natif, sauf la rangée du titre hors de l'onglet, qui montre ce qui est dessous (remplie, elle
     restait blanche : la recomposition de la seule fenêtre, quand son tampon arrive, ne la recopie
     pas)"
    self hasBufferOfSize ifFalse: [
      (aScreen isDecorating and: [bounds height > 1])
        ifTrue: [
          aScreen fill: (aRect intersect: (Rect x: bounds x y: bounds y width: self tabColumns height: 1)) code: 32 attr: 0.
          aScreen fill: (aRect intersect: (Rect x: bounds x y: bounds y + 1 width: bounds width height: bounds height - 1)) code: 32 attr: 0]
        ifFalse: [aScreen fill: (bounds intersect: aRect) code: 32 attr: 0]].
    buffer isNil ifTrue: [^self].
    "à l'écran natif, la rangée du titre n'est que l'onglet : le reste montre ce qui est dessous"
    (buffer isDecorating and: [bounds height > 1])
      ifTrue: [
        aScreen blit: buffer x: bounds x y: bounds y clip: (aRect intersect: (Rect x: bounds x y: bounds y width: self tabColumns height: 1)).
        aScreen blit: buffer x: bounds x y: bounds y clip: (aRect intersect: (Rect x: bounds x y: bounds y + 1 width: bounds width height: bounds height - 1))]
      ifFalse: [aScreen blit: buffer x: bounds x y: bounds y clip: aRect].
    (active and: [buffer isCursorShown]) ifTrue: [
      (aRect containsX: buffer cursorX + bounds x y: buffer cursorY + bounds y) ifTrue: [
        aScreen cursorX: buffer cursorX + bounds x y: buffer cursorY + bounds y; showCursor]]
  ]
  isCloseX: x y: y [ ^y = 0 and: [x = (self isNativeFrame ifTrue: [1] ifFalse: [bounds width - 3])] ]
  isTitleX: x y: y [ ^y = 0 and: [(self isCloseX: x y: y) not and: [(self isZoomX: x y: y) not and: [(self isMiniX: x y: y) not and: [x < self tabColumns]]]] ]
  isCornerX: x y: y [ ^x >= (bounds width - 2) and: [y = (bounds height - 1)] ]
  isFrameX: x y: y [ ^x = 0 or: [y = 0 or: [x = (bounds width - 1) or: [y = (bounds height - 1)]]] ]
  "le point (coordonnées de l'écran) est sur la fenêtre : à l'écran natif, la rangée du titre
   n'est à elle que sur son onglet"
  hitsX: x y: y [
    (bounds containsX: x y: y) ifFalse: [^false].
    ^y > bounds y or: [x < (bounds x + self tabColumns)]
  ]

  "--- événements"
  handleKey: ev [
    | c v |
    c := Key code: ev.
    "dialogue de la fenêtre : il reçoit toutes les touches"
    self dialog isNil ifFalse: [^self dialog handleKey: ev].
    (c = Key escape and: [self dragSession notNil]) ifTrue: [^self cancelDrag].
    (View focusMnemonic: ev in: self) ifTrue: [^true].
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
    "Ctrl-C hors d'un texte : copie l'élément choisi (liste, tableau, arbre)"
    ((Key ctrl: ev) and: [c = 99 and: [(Key alt: ev) not]]) ifTrue: [^self copyFocused].
    ^false
  ]
  "--- presse-papiers : vue qui a le focus (Couper, Copier, Coller des menus et du clic droit)"
  editView [ | d | d := self dialog. d isNil ifTrue: [^self focusView]. ^(d respondsTo: #focusView) ifTrue: [d focusView] ifFalse: [nil] ]
  copyFocused [
    | v |
    v := self editView.
    (v notNil and: [v copyToClipboard]) ifFalse: [^false].
    desktop isNil ifFalse: [desktop message: 'Copié'].
    ^true
  ]
  cutFocused [ | v | v := self editView. ^v notNil and: [v cutToClipboard] ]
  pasteFocused [ | v | v := self editView. ^v notNil and: [v pasteFromClipboard] ]
  pasteText: aString [ | v | v := self editView. ^v notNil and: [v pasteText: aString] ]
  selectAllFocused [ | v | v := self editView. ^v notNil and: [v selectAllContent] ]
  "entrées Couper, Copier, Coller, Tout sélectionner pour la vue qui a le focus (vide si elle n'a
   rien à copier ni à coller)"
  editEntries [
    | v r |
    v := self editView.
    v isNil ifTrue: [^#()].
    r := OrderedCollection new.
    v canPasteText ifTrue: [
      r add: 'Couper (Ctrl-X)' -> (v canCutText ifTrue: [[self cutFocused]] ifFalse: [#disabled])].
    (v canPasteText or: [v clipboardText notNil]) ifTrue: [
      r add: 'Copier (Ctrl-C)' -> (v clipboardText notNil ifTrue: [[self copyFocused]] ifFalse: [#disabled])].
    v canPasteText ifTrue: [r add: 'Coller (Ctrl-V)' -> [self pasteFocused]].
    v canSelectAll ifTrue: [r add: 'Tout sélectionner (Alt-A)' -> [self selectAllFocused]].
    ^r asArray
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
    "une surimpression reste au-dessus de ce qui vient d'être redessiné"
    self popup isNil ifFalse: [| v | v := self popup. v drawOn: (aCanvas sub: (Rect x: v absoluteX y: v absoluteY width: v width height: v height))].
    self padFrameOn: (aCanvas sub: bounds).
    ^true
  ]
  "m en coordonnées de la fenêtre"
  handleMouse: m [
    | target |
    self dialog isNil ifFalse: [^self dialogMouse: m].
    self dragSession isNil ifFalse: [^self dragSessionMouse: m].
    target := capture.
    target isNil ifTrue: [ | hit |
      ((m x between: 1 and: bounds width - 1 - self rightFrame) and: [m y between: 1 and: bounds height - 2]) ifFalse: [^false].
      hit := self popupMouse: m.
      hit isNil ifFalse: [^hit first handleMouse: hit last].
      target := content viewAtX: m x - 1 y: m y - 1].
    m isPress ifTrue: [
      capture := target.
      self propertyAt: #pressAt put: {m x. m y}.
      "clic droit aussi : le menu contextuel (Couper, Copier, Coller…) vise la vue cliquée"
      (m isLeft or: [m isRight]) ifTrue: [target focusTarget ifNotNil: [:f | self focusView: f]]].
    (m isDrag and: [self startDragWith: m]) ifTrue: [^true].
    m isRelease ifTrue: [capture := nil].
    ^target handleMouse: (m translatedX: bounds x - target absoluteX y: bounds y - target absoluteY)
  ]
  releaseCapture [ capture := nil ]
  "--- glisser-déposer (92-wzdrag.st) : le pointeur s'éloigne de deux cellules de l'appui sur une
   vue qui offre un objet ; avec un bureau, il suit le glissé (même vers une autre fenêtre), sans
   bureau la fenêtre le fait"
  startDragWith: m [
    | p o s v |
    p := self propertyAt: #pressAt.
    (p isNil or: [capture isNil or: [m isLeft not]]) ifTrue: [^false].
    ((m x - p first) abs + (m y - p last) abs) < 2 ifTrue: [^false].
    v := capture.
    self propertyAt: #pressAt put: nil.
    o := v dragObjectAtX: p first + bounds x - v absoluteX y: p last + bounds y - v absoluteY.
    o isNil ifTrue: [^false].
    s := DragSession source: v object: o.
    s window: self.
    capture := nil.
    desktop isNil
      ifTrue: [s moveToX: m x y: m y. self propertyAt: #drag put: s. needsFull := true]
      ifFalse: [s moveToX: m x + bounds x y: m y + bounds y. desktop beginDrag: s].
    ^true
  ]
  dragSession [ ^self propertyAt: #drag ]
  dragSessionMouse: m [
    | s t ok |
    s := self dragSession.
    s moveToX: m x y: m y.
    t := s targetIn: self atWindowX: m x y: m y.
    s target: (t isNil ifTrue: [nil] ifFalse: [t first]).
    needsFull := true.
    m isRelease ifFalse: [^true].
    self propertyAt: #drag put: nil.
    ok := s dropIn: self atWindowX: m x y: m y.
    s source dragFinished: s accepted: ok.
    ^true
  ]
  cancelDrag [
    | s |
    s := self dragSession.
    s isNil ifTrue: [^false].
    self propertyAt: #drag put: nil.
    needsFull := true.
    s source dragFinished: s accepted: false.
    ^true
  ]
  "vue sous le point (coordonnées de la fenêtre) et point local : #(vue x y), ou nil hors du contenu"
  viewAtWindowX: lx y: ly [
    | v |
    ((lx between: 1 and: bounds width - 1 - self rightFrame) and: [ly between: 1 and: bounds height - 2]) ifFalse: [^nil].
    v := content viewAtX: lx - 1 y: ly - 1.
    v isNil ifTrue: [^nil].
    ^{v. lx + bounds x - v absoluteX. ly + bounds y - v absoluteY}
  ]
  "entrées du menu contextuel"
  menuEntries [
    | r edit v |
    r := OrderedCollection new.
    "texte : Couper, Copier, Coller… en tête ; liste, tableau, arbre : Copier après les actions"
    edit := self editEntries.
    v := self editView.
    (v notNil and: [v canSelectAll]) ifTrue: [r addAll: edit. edit := #()].
    menuBlock isNil ifFalse: [r addAll: menuBlock value].
    r addAll: edit.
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
  "the root of the tree after inserting w next to the leaf of prev (or of the root), splitting it
   along its longer side within area (the desktop's cells or the window manager's pixels)"
  Tile class >> insert: w after: prev into: root in: area [
    | leaf old o split p i r |
    leaf := Tile leaf: w.
    root isNil ifTrue: [^leaf].
    old := prev isNil ifTrue: [nil] ifFalse: [root leafFor: prev].
    old isNil ifTrue: [old := root].
    r := old rectIn: area.
    o := r width >= (r height * 2) ifTrue: [#horizontal] ifFalse: [#vertical].
    p := old parent.
    (p notNil and: [p orientation == o]) ifTrue: [
      i := p indexOf: old.
      p add: leaf weight: (p weights at: i) at: i + 1.
      ^root].
    split := Tile split: o.
    p isNil
      ifTrue: [r := split]
      ifFalse: [i := p indexOf: old. p kids at: i put: split. split parent: p. r := root].
    split add: old weight: 1 at: 1.
    split add: leaf weight: 1 at: 2.
    ^r
  ]
  "the root of the tree without the leaf of w (a split left with one child is replaced by it)"
  Tile class >> remove: w from: root [
    | leaf p only gp i |
    root isNil ifTrue: [^nil].
    leaf := root leafFor: w.
    leaf isNil ifTrue: [^root].
    p := leaf parent.
    p isNil ifTrue: [^nil].
    p removeKid: leaf.
    p kids size = 1 ifFalse: [^root].
    only := p kids first.
    gp := p parent.
    gp isNil ifTrue: [only parent: nil. ^only].
    i := gp indexOf: p. gp kids at: i put: only. only parent: gp.
    ^root
  ]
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
    confirm ifTrue: [label := label , (I18n locale = #en ifTrue: ['(y/n) '] ifFalse: ['(o/n) '])].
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
    desktop isCompositor ifTrue: [^stream nextPutAll: aString].
    desktop deferUI: [stream nextPutAll: aString].
    ^aString
  ]
  nextPut: c [
    desktop isCompositor ifTrue: [^stream nextPut: c].
    desktop deferUI: [stream nextPut: c].
    ^c
  ]
  size [ ^stream size ]
  contents [ ^stream contents ]
  isEmpty [ ^stream isEmpty ]
  reset [ stream reset ]
  "les autres messages (nl, tab, print:…) sont transmis au flux, par la file hors de l'interface"
  doesNotUnderstand: aMessage [
    desktop isCompositor ifTrue: [^stream perform: aMessage selector withArguments: aMessage arguments].
    desktop deferUI: [stream perform: aMessage selector withArguments: aMessage arguments].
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
  | events eventTotal eventMax frames frameTotal frameMax loops |
  DesktopStats class >> new [ ^self basicNew reset ]
  reset [ events := 0. eventTotal := 0. eventMax := 0. frames := 0. frameTotal := 0. frameMax := 0. loops := 0 ]
  "tours de la boucle du bureau"
  loops [ ^loops ]
  noteLoop [ loops := loops + 1 ]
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
      nextPutAll: ' ms, max '; print: frameMax // 1000; nextPutAll: ' ms) loops '; print: loops
  ]
]

View subclass: Desktop [
  | screen windows opened tiles mode zoomed overlay quit drag message transcript damage seen deferred uiProcess tipView hoverPending hoverArmed hoverSem hoverProc keys applications foreground stats pendingEvent held lastTarget inputEnded watchdog pasting watchdogSem watchdogSleeping device fullWindow |
  Current := nil.
  LastStats := nil.
  "durée maximale (µs) d'une suite d'événements traités sans redessiner"
  MaxBatchMicros := 500000.
  "au-delà (µs), une application occupée ne répond pas : la saisie ne l'attend plus"
  UnresponsiveMicros := 3000000.
  "journal des événements (mise au point) : nil, ou une collection où noter #(genre événement fenêtre)"
  InputLog := nil.
  "réveil du compositeur (attente de l'entrée du terminal) depuis le processus d'une application, même
   placée dans un vat léger (le réveil y est refusé) : une capacité du seul genre #terminal, gardée
   ici et servie seulement pour ce réveil"
  WakeCapability := nil.
  Desktop class >> initWakeCapability [
    (WakeCapability isNil and: [Capability system notNil]) ifTrue: [WakeCapability := Capability system attenuateTo: #terminal]
  ]
  Desktop class >> wakeCompositor [
    "écran natif : le réveil est une file en mémoire, sans autorité"
    (Current notNil and: [Current device isNative]) ifTrue: [^Current device wakeUp].
    WakeCapability isNil ifTrue: [^Terminal wakeUp].
    WakeCapability grant: [Terminal wakeUp]
  ]
  Desktop class >> inputLog: aCollection [ InputLog := aCollection ]
  Desktop class >> inputLog [ ^InputLog ]
  Desktop class >> unresponsiveMicros [ ^UnresponsiveMicros ]
  Desktop class >> unresponsiveMicros: us [ UnresponsiveMicros := us ]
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
  "le bureau de cette VM : celui d'une application dans sa propre VM (93-remoteapp.st), qui ne
   tourne pas (Desktop>>run le pose pour le bureau du terminal)"
  Desktop class >> current: aDesktop [ Current := aDesktop ]
  "priorité du compositeur (au-dessus des applications, userInterruptPriority, et de leurs calculs)"
  Desktop class >> compositorPriority [ ^6 ]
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
  "variables partagées par tous les domaines (étape 6) : le bureau (un seul, dans l'hôte)"
  Desktop class >> sharedVariables [ ^#(#Actions #Current #HoverDelay #InputLog #LastStats #MaxBatchMicros #Tools #UnresponsiveMicros #WakeCapability) ]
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
    a name: #tutorialHelp label: 'Tutoriels' do: [:d | d showTutorials].
    ^a
  ]
  Desktop class >> keymap [ ^Keymap shared: #desktop ifAbsent: [self resetKeymap] ]
  Desktop class >> resetKeymap [
    | k |
    k := Keymap shared: #desktop.
    #(#('Ctrl-Q' #quit) #('F1' #help) #('F2' #toggleMode) #('F3' #toggleZoom) #('F4' #closeWindow)
      #('F8' #nextWindow) #('Shift-F8' #previousWindow) #('F10' #mainMenu) #('Alt-M' #mainMenu) #('Alt-R' #rotateSplit)
      #('F9' #menuBar) #('Alt-L' #launcher) #('Alt-X' #palette) #('Shift-F1' #tutorialHelp))
      do: [:p | k bind: (p at: 1) to: (p at: 2)].
    #('Left' 'Right' 'Up' 'Down') do: [:dir |
      k bind: 'Alt-' , dir to: ('focus' , dir) asSymbol.
      k bind: 'Alt-Shift-' , dir to: ('move' , dir) asSymbol.
      k bind: 'Ctrl-Alt-' , dir to: ('resize' , dir) asSymbol].
    ^k
  ]
  "plein écran sur le terminal jusqu'à Ctrl-Q"
  "l'alerte de mémoire basse (LowSpaceWatcher) en notification, le temps que le bureau tourne"
  Desktop class >> open [ ^self openOn: TerminalDevice new ]
  "le bureau dans une fenêtre native (IHM native : cellules peintes aux couleurs du thème)"
  Desktop class >> openNative [
    | dev |
    dev := NativeCellDevice open.
    ^[self openOn: dev] ensure: [dev close]
  ]
  Desktop class >> openOn: aDevice [ ^self openOn: aDevice prepare: nil ]
  "aBlock (or nil) gets the desktop before it runs"
  Desktop class >> openOn: aDevice prepare: aBlock [
    | d h |
    d := self on: (Screen width: aDevice columns height: aDevice rows).
    d device: aDevice.
    aBlock isNil ifFalse: [aBlock value: d].
    h := LowSpaceWatcher when: [:level :pct |
      d notify: (LowSpaceWatcher messageFor: pct level: level) severity: (level >= 2 ifTrue: [#error] ifFalse: [#warning]) ms: 10000].
    ^[d run] ensure: [LowSpaceWatcher remove: h]
  ]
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
    held := OrderedCollection new.
    device := TerminalDevice new.
    bounds := aScreen bounds
  ]
  device [ ^device ]
  device: aDevice [
    device := aDevice.
    aDevice isNative ifTrue: [
      screen collectDecorations. Theme current scrollSide: aDevice settings scrollSide.
      (aDevice respondsTo: #nudgeTarget:) ifTrue: [aDevice nudgeTarget: [:cx :cy | self wheelViewRectAtX: cx y: cy]].
      (aDevice respondsTo: #filesTarget:) ifTrue: [aDevice filesTarget: [:paths :cx :cy | self deferUI: [self dropFiles: paths atX: cx y: cy]]].
      (aDevice respondsTo: #windowTarget:) ifTrue: [aDevice windowTarget: [:w :ev | self deferUI: [self detachedEvent: ev for: w]]].
      (aDevice respondsTo: #a11yTarget:) ifTrue: [aDevice a11yTarget: [{self accessibilityNodes. self a11yFocus}]]]
  ]
  "forme du pointeur de l'écran natif sous l'événement m (le périphérique ne l'envoie que si elle change)"
  updateCursorFor: m [ device cursor: (self cursorAtX: m x y: m y) ]
  cursorAtX: cx y: cy [
    | w lx ly r |
    drag notNil ifTrue: [
      (drag at: 1) == #resize ifTrue: [^#resize].
      (drag at: 1) == #tile ifTrue: [^#resizeH].
      ^#move].
    overlay notNil ifTrue: [^#arrow].
    (cy = 0 or: [screen isDecorating and: [cx >= (screen width - self dockColumns)]]) ifTrue: [^#arrow].
    w := self windowAtX: cx y: cy.
    w isNil ifTrue: [^#arrow].
    (w application notNil and: [w application isUnresponsive]) ifTrue: [^#wait].
    lx := cx - w bounds x. ly := cy - w bounds y.
    ((w isCloseX: lx y: ly) or: [(w isZoomX: lx y: ly) or: [w isMiniX: lx y: ly]]) ifTrue: [^#hand].
    (w isTitleX: lx y: ly) ifTrue: [^mode == #floating ifTrue: [#move] ifFalse: [#arrow]].
    (mode == #floating and: [zoomed not and: [w isCornerX: lx y: ly]]) ifTrue: [^#resize].
    r := w viewAtWindowX: lx y: ly.
    r isNil ifTrue: [^#arrow].
    ^(r at: 1) cursorAtX: (r at: 2) y: (r at: 3)
  ]
  "rectangle (cellules de l'écran) de la vue qui défile sous la cellule (cx, cy), ou nil : celle que la
   molette ferait défiler (défilement au pixel près de l'écran natif)"
  wheelViewRectAtX: cx y: cy [
    | w r v |
    (overlay notNil or: [drag notNil]) ifTrue: [^nil].
    w := self windowAtX: cx y: cy.
    w isNil ifTrue: [^nil].
    r := w viewAtWindowX: cx - w bounds x y: cy - w bounds y.
    r isNil ifTrue: [^nil].
    v := r first.
    [v notNil and: [(v respondsTo: #scrollBy:) not]] whileTrue: [v := v parent].
    v isNil ifTrue: [^nil].
    ^(Rect x: v absoluteX y: v absoluteY width: v bounds width height: v bounds height) intersect: w bounds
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
      w application isNil ifFalse: [r add: (KeyLayer keymap: w application keymap owner: w application)].
      "les actions de la vue, de la fenêtre et de l'application sont exécutées par l'application"
      w isAsync ifTrue: [r do: [:l | l application: w application]]].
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
    self isCompositor ifFalse: [^self deferUI: [self message: aString]].
    message := aString. damage := #all
  ]

  "--- processus : le compositeur (processus du bureau, priorité 6) tient les fenêtres, les menus,
   les invites, la barre d'état et compose l'écran ; chaque application a son processus
   (priorité 5) pour son propre code. Le compositeur n'attend jamais une application : il lui poste
   du travail (Application>>post:) ; une application peut attendre le compositeur (syncUI:)."
  uiProcess [ ^uiProcess ]
  isRunning [ ^uiProcess notNil ]
  "vrai dans le compositeur (ou si le bureau ne tourne pas : tests)"
  isCompositor [ ^uiProcess isNil or: [uiProcess == Processor activeProcess] ]
  "vrai dans un processus d'interface : le compositeur, ou le processus d'une application"
  isUIProcess [
    | app |
    self isCompositor ifTrue: [^true].
    app := Application current.
    ^app notNil and: [app process == Processor activeProcess]
  ]
  "aBlock sera exécuté par le compositeur, au prochain tour de sa boucle (tout de suite si le bureau
   ne tourne pas : tests)"
  deferUI: aBlock [
    uiProcess isNil ifTrue: [^aBlock value].
    deferred nextPut: aBlock.
    Desktop wakeCompositor
  ]
  "exécute aBlock dans le compositeur et renvoie sa valeur (directement si on y est déjà)"
  syncUI: aBlock [
    | done r |
    self isCompositor ifTrue: [^aBlock value].
    done := Semaphore new.
    self deferUI: [[r := aBlock value] ensure: [done signal]].
    done wait.
    ^r
  ]
  "aBlock exécuté « par l'interface » : par l'application de l'appelant (son processus, ou un calcul
   qu'elle a lancé : ToolJob, minuterie, client réseau…) si elle a un processus, sinon par le
   compositeur"
  defer: aBlock [
    | app |
    app := Application current.
    (app notNil and: [app isAsync]) ifTrue: [^app post: aBlock].
    ^self deferUI: aBlock
  ]
  sync: aBlock [
    | app |
    app := Application current.
    (app notNil and: [app isAsync]) ifTrue: [^app sync: aBlock].
    ^self syncUI: aBlock
  ]
  "une application a redessiné ses fenêtres : recomposer l'écran"
  noteRendered [ self noteRendered: #all ]
  "une application a redessiné les fenêtres ws (dans son processus) : le compositeur ne recompose
   qu'elles et celles qui sont dessus (drawRendered:) ; #all : tout l'écran. La note passe par la
   file du compositeur (runDeferred), seul à lire et écrire l'ensemble des fenêtres notées"
  noteRendered: ws [
    InputLog isNil ifFalse: [InputLog add: {#rendered. Delay clock. damage}].
    uiProcess isNil
      ifTrue: [self addRendered: ws]
      ifFalse: [deferred nextPut: {#rendered. ws}].
    damage isNil ifTrue: [damage := #composite]. Desktop wakeCompositor ]
  addRendered: ws [
    | r |
    r := self propertyAt: #rendered.
    r == #all ifTrue: [^self].
    ws == #all ifTrue: [^self propertyAt: #rendered put: #all].
    r isNil ifTrue: [r := IdentitySet new. self propertyAt: #rendered put: r].
    r addAll: ws
  ]
  "fenêtres notées depuis le dernier dessin (nil, #all ou un ensemble), remises à nil"
  takeRendered [
    | r |
    self hasProps ifFalse: [^nil].
    r := self propertyAt: #rendered.
    r isNil ifFalse: [self propertyAt: #rendered put: nil].
    ^r
  ]
  "exécute une action pour sa cible (dans le processus de l'application cible s'il y en a un) ;
   vrai si elle est active"
  run: anAction for: aTarget [
    ((aTarget isKindOf: Application) and: [aTarget isAsync]) ifFalse: [^anAction runFor: aTarget].
    (anAction isEnabledFor: aTarget) ifFalse: [^false].
    aTarget post: [anAction runFor: aTarget].
    ^true
  ]
  "entrées de menu (libellé -> bloc, sous-menus) dont les blocs sont exécutés par l'application"
  entries: aCollection forApp: anApp [
    (anApp isNil or: [anApp isAsync not]) ifTrue: [^aCollection].
    ^aCollection collect: [:e |
      (e value isArray)
        ifTrue: [e key -> (self entries: e value forApp: anApp) asArray]
        ifFalse: [(e value isKindOf: BlockClosure) ifTrue: [e key -> [anApp post: e value]] ifFalse: [e]]]
  ]
  "bloc d'une invite / d'un dialogue de l'appelant : exécuté par son application"
  "rappel d'un menu ou d'une invite : exécuté par l'application qui l'a ouvert ; si elle s'est
   terminée entre-temps (le lanceur se ferme après avoir lancé une application qui pose des
   questions), par le compositeur (sinon le rappel serait perdu)"
  appBlock: aBlock [
    | app |
    app := Application current.
    (app isNil or: [app isAsync not]) ifTrue: [^aBlock].
    aBlock numArgs = 0 ifTrue: [^[app appState == #quit ifTrue: [aBlock value] ifFalse: [app post: [aBlock value]]]].
    ^[:x | app appState == #quit ifTrue: [aBlock value: x] ifFalse: [app post: [aBlock value: x]]]
  ]
  "exécute les blocs en attente ; une erreur est affichée dans la barre d'état"
  runDeferred [
    | b |
    [(b := deferred tryNext) notNil] whileTrue: [
      (b isArray and: [b size = 2 and: [b first == #rendered]])
        ifTrue: [self addRendered: (b at: 2)]
        ifFalse: [
          damage := #all.
          [b value] on: Error do: [:e | message := 'Erreur : ', e messageText. e return: nil]]]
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
  "zone des fenêtres : sous la barre des menus, au-dessus de la ligne d'état ; à l'écran natif (Dock
   de NeXT) jusqu'en bas, à gauche du Dock"
  area [
    screen isDecorating ifTrue: [^Rect x: 0 y: 1 width: (screen width - self dockColumns max: 1) height: (screen height - 1 max: 1)].
    ^Rect x: 0 y: 1 width: screen width height: (screen height - 2 max: 1)
  ]
  "--- plein écran : une seule fenêtre sur tout l'écran, son cadre au-delà des bords (ni barre des
   menus ni ligne d'état) ; les touches du bureau restent actives ; Desktop>>exitFullScreen, ou la
   fermeture de la fenêtre, en sort"
  fullScreenWindow [ ^fullWindow ]
  isFullScreen [ ^fullWindow notNil ]
  fullScreen: aWindow [
    self isCompositor ifFalse: [^self syncUI: [self fullScreen: aWindow]].
    (windows includes: aWindow) ifFalse: [^self].
    fullWindow := aWindow.
    self activate: aWindow.
    damage := #all.
    self relayout
  ]
  exitFullScreen [
    self isCompositor ifFalse: [^self syncUI: [self exitFullScreen]].
    fullWindow isNil ifTrue: [^self].
    fullWindow := nil.
    damage := #all.
    self relayout
  ]
  "zone où les fenêtres sont composées"
  windowsArea [ ^fullWindow isNil ifTrue: [self area] ifFalse: [screen bounds] ]
  "la fenêtre du dessus (une fenêtre réduite en tuile n'est jamais active)"
  active [
    | w |
    windows isEmpty ifTrue: [^nil].
    w := windows last.
    w isMinimized ifFalse: [^w].
    windows reverseDo: [:x | x isMinimized ifFalse: [^x]].
    ^nil
  ]
  "réduit w en tuile du Dock (écran natif) : ni dessinée ni touchée, en dessous des autres ; activer
   la fenêtre (tuile, menu) la rend"
  minimize: w [
    | from |
    self isCompositor ifFalse: [^self syncUI: [self minimize: w]].
    (windows includes: w) ifFalse: [^self].
    from := w bounds.
    w minimized: true.
    w active: false.
    self tileRemove: w.
    windows remove: w.
    windows addFirst: w.
    zoomed := false.
    self activate: self active.
    self relayout.
    "écran natif : des cadres de la fenêtre vers sa tuile du Dock (épique #522, étape 11)"
    self motion: {#zoom. from. self dockTileOf: w}
  ]
  "fenêtres dans l'ordre d'ouverture (barre du haut)"
  opened [ ^opened ]

  "--- fenêtres"
  open: aView title: aString [ ^self syncUI: [self addWindow: (Window on: aView title: aString)] ]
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
    self isCompositor ifFalse: [^self syncUI: [self close: w]].
    (windows includes: w) ifFalse: [^self].
    w closeGuard isNil ifTrue: [^self forceClose: w].
    "la garde est du code de l'application (confirmation…)"
    w inApp: [w closeGuard value: [self forceClose: w]]
  ]
  forceClose: w [
    | app |
    self isCompositor ifFalse: [^self syncUI: [self forceClose: w]].
    (windows includes: w) ifFalse: [^self].
    windows remove: w.
    opened remove: w.
    self tileRemove: w.
    w active: false.
    app := w application.
    w inApp: [w closed. app isNil ifFalse: [app appWindowClosed: w]].
    windows isEmpty ifTrue: [zoomed := false].
    fullWindow == w ifTrue: [fullWindow := nil].
    self activate: self active.
    self relayout.
    self noteForeground
  ]
  closeAll [ windows asArray do: [:w | self close: w] ]
  "met w au premier plan et lui donne le focus"
  activate: w [
    self isCompositor ifFalse: [^self syncUI: [self activate: w]].
    damage := #all.
    windows do: [:x | x active: false].
    w isNil ifTrue: [^self].
    w isMinimized ifTrue: [
      w minimized: false.
      self tileInsert: w after: self active].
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
    self isCompositor ifFalse: [^self syncUI: [self relayout]].
    damage := #all.
    a := self area.
    fullWindow isNil ifFalse: [^fullWindow bounds: (Rect x: -1 y: -1 width: screen width + 2 height: screen height + 2)].
    (zoomed and: [self active notNil]) ifTrue: [^self active bounds: a].
    mode == #tiling
      ifTrue: [tiles isNil ifFalse: [tiles layoutIn: a]]
      ifFalse: [windows do: [:w | w floatBounds: (self clampFloat: w floatBounds). w bounds: w floatBounds]]
  ]
  "fenêtre w déplacée depuis before (cellules) : sur l'écran natif, l'image déjà peinte est décalée
   (copie de pixels, faite aussi par l'assistant dans la sienne) au lieu d'être repeinte. Le
   décalage porte sur l'englobant des deux positions ; la comparaison des cellules repeint ensuite
   ce qui diffère (zone découverte, fenêtres qui recouvrent). Seulement quand la copie couvre surtout
   la fenêtre (englobant d'au plus deux fois sa surface) : un grand saut se repeint"
  moved: w from: before [
    | after u |
    (device notNil and: [device isNative]) ifFalse: [^self].
    after := w bounds.
    (before isEmpty or: [before = after]) ifTrue: [^self].
    (before width = after width and: [before height = after height]) ifFalse: [^self].
    u := before merge: after.
    u area <= (2 * before area) ifFalse: [^self].
    "avec la marge de l'ombre (une cellule à droite et en bas) : décalée avec la fenêtre, elle n'est
     pas repeinte à ses deux places à chaque pas ; la comparaison des cellules repeint ce que la
     marge a emporté d'autre (fond, fenêtre voisine)"
    u := Rect x: u left y: u top width: u width + 1 height: u height + 1.
    device scroll: u dx: after left - before left dy: after top - before top on: screen
  ]
  mode: aSymbol [ self isCompositor ifFalse: [^self syncUI: [self mode: aSymbol]]. mode := aSymbol. zoomed := false. self relayout ]
  toggleMode [ self mode: (mode == #floating ifTrue: [#tiling] ifFalse: [#floating]) ]
  toggleZoom [ self isCompositor ifFalse: [^self syncUI: [self toggleZoom]]. zoomed := zoomed not. self relayout ]
  "insère w dans l'arbre à côté de la fenêtre prev (découpe selon sa plus grande dimension)"
  tileInsert: w after: prev [ tiles := Tile insert: w after: prev into: tiles in: self area ]
  tileRemove: w [ tiles := Tile remove: w from: tiles ]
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
  "aCancelBlock (sans argument) si l'invite est annulée"
  prompt: aLabel initial: aString then: aBlock else: aCancelBlock [
    self openPrompt: (PromptBox label: aLabel initial: aString) then: aBlock else: aCancelBlock
  ]
  "invite masquée (mot de passe)"
  promptSecret: aLabel then: aBlock [ ^self promptSecret: aLabel then: aBlock else: nil ]
  promptSecret: aLabel then: aBlock else: aCancelBlock [
    | p |
    p := PromptBox label: aLabel initial: ''.
    p input masked: true.
    self openPrompt: p then: aBlock else: aCancelBlock
  ]
  "question oui/non : aBlock reçoit true ou false (rien si annulée)"
  confirm: aLabel then: aBlock [ self openPrompt: (PromptBox confirm: aLabel) then: aBlock ]
  "choix d'une touche parmi keys (String) : aBlock reçoit la lettre (minuscule)"
  choose: aLabel keys: keys then: aBlock [ self openPrompt: (PromptBox choose: aLabel keys: keys) then: aBlock ]
  openPrompt: aPromptBox then: aBlock [ ^self openPrompt: aPromptBox then: aBlock else: nil ]
  "les deux blocs sont exécutés par l'application qui a ouvert l'invite (appBlock:)"
  openPrompt: aPromptBox then: aBlock else: aCancelBlock [
    | b c |
    self isCompositor ifFalse: [
      b := self appBlock: aBlock.
      c := aCancelBlock isNil ifTrue: [nil] ifFalse: [self appBlock: aCancelBlock].
      ^self deferUI: [self openPrompt: aPromptBox then: b else: c]].
    aPromptBox bounds: (Rect x: 0 y: (screen height - 1 max: 0) width: screen width height: 1).
    aPromptBox onClose: [:answer |
      overlay == aPromptBox ifTrue: [overlay := nil].
      damage := #all.
      answer isNil
        ifTrue: [aCancelBlock isNil ifFalse: [aCancelBlock numArgs = 0 ifTrue: [aCancelBlock value] ifFalse: [aCancelBlock value: nil]]]
        ifFalse: [aBlock value: answer]].
    "invite prête avant d'être montrée (comme openMenu:)"
    damage := #all.
    overlay := aPromptBox
  ]
  "titre d'un menu surgissant de NeXT : l'application active, sinon le bureau"
  popupMenuTitle [
    | app |
    app := self activeApplication.
    ^app isNil ifTrue: [I18n ui: 'Bureau'] ifFalse: [app appName]
  ]
  openMenu: entries atX: x y: y [
    | app m |
    app := Application current.
    self isCompositor ifFalse: [^self deferUI: [self openMenu: (self entries: entries forApp: app) atX: x y: y]].
    "menu complet avant d'être montré : une touche traitée entre-temps (autre processus) le trouve prêt"
    m := PopupMenu entries: entries.
    screen isDecorating ifTrue: [m compact: true].
    "menus de NeXT (réglage des menus #vertical, thème nuit) : un menu surgissant en a l'allure
     (titre noir, rangées en relief, sous-menus en cascade), comme le menu ≡"
    self menuStyle == #vertical ifTrue: [m style: #vertical title: self popupMenuTitle].
    "écran natif : les menus de NeXT ont des rangées de 20 px (maquettes), hors de la grille"
    (device notNil and: [device isNative and: [device painter notNil]]) ifTrue: [ | d |
      d := device.
      m pitch: {d painter cellHeight. d painter theme px: 20. [d lastSubY]}].
    m fitAtX: x y: y in: screen bounds.
    m onClose: [:e | overlay == m ifTrue: [overlay := nil]. damage := #all].
    damage := #all.
    overlay := m.
    "écran natif : le menu se dévoile de haut en bas (épique #522, étape 11)"
    self motion: {#reveal. m bounds}
  ]
  "menu ≡ (allégé) : lanceur, applications (sous-menu : une initiale choisit), fenêtres ouvertes,
   disposition, zoom, aide, quitter"
  mainMenuEntries [
    | r apps wins |
    r := OrderedCollection new.
    r add: (I18n ui: 'Lanceur… (Alt-L)') -> [self openLauncher].
    apps := Desktop tools collect: [:a | a key -> [a value value: self]].
    r add: (I18n ui: 'Applications') -> apps asArray.
    wins := OrderedCollection new.
    opened doWithIndex: [:w :i | wins add: i printString , ': ' , w title -> [self activate: w]].
    wins isEmpty ifFalse: [r add: (I18n ui: 'Fenêtres') -> wins asArray].
    r add: (I18n ui: (mode == #floating ifTrue: ['Pavage (F2)'] ifFalse: ['Fenêtres flottantes (F2)'])) -> [self toggleMode].
    self active isNil ifFalse: [
      r add: 'Zoom (F3)' -> [self toggleZoom].
      r add: (I18n ui: 'Fermer la fenêtre (F4)') -> [self close: self active]].
    r add: (I18n ui: 'Commandes… (Alt-X)') -> [self openPalette].
    r add: (I18n ui: 'Aide (F1)') -> [self showHelp].
    r add: (I18n ui: 'Tutoriels (Shift-F1)') -> [self showTutorials].
    r add: (I18n ui: 'Interface / langue') -> { 'English' -> [self useLanguage: #en]. 'Français' -> [self useLanguage: #fr] }.
    r add: (I18n ui: 'Quitter (Ctrl-Q)') -> [self quit].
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
    | t window |
    t := TextView new.
    t text: self helpText; readOnly: true.
    window := opened detect: [:w | (w propertyAt: #shortcutHelp) == true] ifNone: [nil].
    window isNil ifTrue: [
      window := self open: t title: 'Aide'.
      window propertyAt: #shortcutHelp put: true.
      window propertyAt: #uiTitle put: 'Aide'].
    self activate: window
  ]

  "--- dessin"
  draw [
    | c t x |
    t := self theme.
    screen hideCursor.
    c := Canvas on: screen.
    fullWindow isNil ifFalse: [
      "et les fenêtres ouvertes par-dessus (dialogues…)"
      (windows copyFrom: (windows indexOf: fullWindow) to: windows size) do: [:w | self composite: w in: screen bounds].
      overlay isNil ifFalse: [overlay drawOn: (c sub: overlay bounds)].
      ^self].
    "fond : inutile si les fenêtres couvrent toute la zone"
    ((mode == #tiling and: [windows notEmpty]) or: [zoomed and: [windows notEmpty]])
      ifFalse: [c fill: screen bounds code: 32 attr: self deskAttr. self drawDeskIconsOn: c].
    self drawTopBarOn: c.
    self drawWindowsOn: c.
    self drawTooltipOn: c.
    self drawDragOn: c.
    self drawToastsOn: c.
    screen isDecorating
      ifTrue: [self drawDockOn: c. self drawMessageOn: c]
      ifFalse: [
        c fill: (Rect x: 0 y: screen height - 1 width: screen width height: 1) attr: t status.
        c text: self statusLineText x: 0 y: screen height - 1 width: screen width attr: t status].
    overlay isNil ifFalse: [overlay drawOn: (c sub: overlay bounds)]
  ]
  "composition : chaque fenêtre (re)dessinée dans son tampon, puis recopiée, de l'arrière vers
   l'avant, dans la zone des fenêtres"
  drawWindowsOn: c [
    | a |
    a := self area.
    (zoomed and: [self active notNil]) ifTrue: [^self composite: self active in: a].
    windows do: [:w | (w isMinimized or: [w == self liftedWindow or: [self isDetached: w]]) ifFalse: [self composite: w in: a]]
  ]
  "une application qui ne répond pas : son titre le dit (dessiné par le compositeur sur son dernier
   tampon)"
  decorateUnresponsive: w in: anArea [
    | c t |
    (w application notNil and: [w application isUnresponsive]) ifFalse: [^self].
    c := (Canvas on: screen) sub: (w bounds intersect: anArea).
    t := ' ' , w title , ' (ne répond pas) '.
    c text: t x: 2 y: 0 width: ((Utf8 columnsOf: t) min: w bounds width - 6) attr: (self theme styleFor: #warning state: #normal) attr + Attr bold.
    c decorate: #wtitle rect: (Rect x: 0 y: 0 width: w bounds width height: 1) data: {t trimSeparators. w isActive. w canZoom}
  ]
  composite: w in: anArea [
    "une fenêtre d'une application qui a son processus : son dernier tampon (elle le redessine
     elle-même) ; la toute première fois, elle est priée de le dessiner"
    w isAsync
      ifTrue: [w buffer isNil ifTrue: [w application post: [w renderDirty. self noteRendered: {w}]]]
      ifFalse: [w renderBuffer].
    w compositeOn: screen clip: anArea.
    self decorateShadowOf: w in: anArea.
    self decorateUnresponsive: w in: anArea
  ]
  "ombre portée de --drop pixels (écran natif, fenêtres flottantes) : calques à droite du cadre et
   sous lui, sur ce qui est dessous"
  "dessine et envoie au terminal"
  refresh [
    self drawDamaged.
    (self propertyAt: #detached) isNil ifFalse: [self presentDetached].
    device present: screen
  ]
  "redessine tout, ou seulement la fenêtre active si elle seule a pu changer"
  drawDamaged [
    | w rendered |
    transcript size = seen ifFalse: [seen := transcript size. damage := #all].
    "survol sans changement, ou réveil sans rien de neuf : rien à redessiner"
    damage == #none ifTrue: [damage := nil. ^self].
    damage isNil ifTrue: [^self].
    rendered := self takeRendered.
    damage == #dropped ifTrue: [
      w := self propertyAt: #dropped.
      self propertyAt: #dropped put: nil.
      damage := #all.
      (rendered ~~ #all and: [(windows includes: w) and: [self canDrawRendered]]) ifTrue: [
        self drawRendered: ((rendered ifNil: [IdentitySet new]) add: w; yourself).
        damage := nil.
        ^self]].
    (damage == #composite and: [rendered notNil and: [rendered ~~ #all and: [self canDrawRendered]]]) ifTrue: [
      self drawRendered: rendered.
      damage := nil.
      ^self].
    w := self active.
    (damage == #active and: [rendered isNil and: [w notNil and: [overlay isNil and: [w isAsync not]]]])
      ifTrue: [
        screen hideCursor.
        w renderDirty.
        (self isDetached: w) ifFalse: [w compositeOn: screen clip: self windowsArea]]
      ifFalse: [self draw. w isNil ifFalse: [w takeDirty]].
    damage := nil
  ]

  "seules des fenêtres d'applications ont changé, et rien n'est peint par-dessus les fenêtres (menu,
   bulle, notification, objet glissé, plein écran, fenêtre agrandie) : recomposer ces fenêtres suffit"
  canDrawRendered [
    | ts |
    (overlay isNil and: [fullWindow isNil and: [zoomed not and: [tipView isNil]]]) ifFalse: [^false].
    (drag isNil or: [(drag at: 1) == #lift]) ifFalse: [^false].
    self dragSession isNil ifFalse: [^false].
    ts := self propertyAt: #toasts.
    ^ts isNil or: [ts isEmpty]
  ]
  "les fenêtres ws redessinées par leurs applications recomposées seules, de l'arrière vers l'avant,
   en entier, avec toutes les fenêtres posées sur l'une d'elles (bornes et ombre comprises), comme
   le ferait le dessin complet : leurs ombres d'avant retirées, la découpe des décorations est la
   même (une décoration coupée en morceaux n'est pas peinte comme entière : son fond est celui de sa
   première cellule). Le dessin complet (draw) recompose toutes les fenêtres, le dock et la barre du
   haut : à chaque touche tapée dans une application, son coût grandissait avec le nombre de
   fenêtres ouvertes"
  drawRendered: ws [
    | a shown members ext shadows |
    a := self area.
    shown := windows reject: [:w | w isMinimized or: [w == self liftedWindow or: [self isDetached: w]]].
    ext := [:w | Rect x: w bounds x y: w bounds y width: w bounds width + 1 height: w bounds height + 1].
    members := OrderedCollection new.
    shown do: [:w |
      ((ws includes: w) or: [members anySatisfy: [:m | (ext value: m) intersects: (ext value: w)]])
        ifTrue: [members add: w]].
    members isEmpty ifTrue: [^self].
    screen isDecorating ifTrue: [
      shadows := OrderedCollection new.
      members do: [:w | shadows addAll: (self shadowRectsOf: w)].
      screen decorations: (screen decorations reject: [:d | d first == #shadow and: [shadows includes: (d at: 2)]])].
    (members includes: self active) ifTrue: [screen hideCursor].
    members do: [:w | self composite: w in: a]
  ]
  "rectangles des ombres de w (decorateShadowOf:in:)"
  shadowRectsOf: w [
    | b |
    b := w bounds.
    ^{Rect x: b right y: b y + 1 width: 1 height: b height - 1. Rect x: b x y: b bottom width: b width + 1 height: 1}
  ]
  decorateShadowOf: w in: anArea [
    | c rs |
    (screen isDecorating and: [mode == #floating and: [zoomed not and: [fullWindow isNil]]]) ifFalse: [^self].
    c := Canvas basicNew setScreen: screen x: 0 y: 0 clip: anArea.
    rs := self shadowRectsOf: w.
    w bounds height > 1 ifTrue: [c decorate: #shadow rect: rs first data: #(#right)].
    c decorate: #shadow rect: rs last data: #(#bottom)
  ]

  "--- événements"
  handleEvent: ev [
    (Key isMouse: ev) ifTrue: [^self handleMouse: (MouseEvent from: ev)].
    ^self handleKey: ev
  ]
  "application de la fenêtre active qui ne répond pas, ou nil"
  unresponsiveActive [ | a | a := self activeApplication. ^(a notNil and: [a isUnresponsive]) ifTrue: [a] ifFalse: [nil] ]
  isEmergencyKey: ev [ ^(Key code: ev) = $c value and: [(Key ctrl: ev) and: [self unresponsiveActive notNil]] ]
  interruptApplication: anApp [
    anApp interrupt.
    message := anApp appName , ' : interruption demandée'.
    damage := #all
  ]
  forceQuitApplication: anApp [
    anApp forceQuit.
    message := anApp appName , ' : fermée de force'.
    damage := #all
  ]
  "menu d'une fenêtre dont l'application ne répond pas (construit par le compositeur)"
  unresponsiveMenuFor: anApp [
    ^{('Interrompre ' , anApp appName , ' (Ctrl-C)') -> [self interruptApplication: anApp].
      ('Fermer ' , anApp appName , ' de force') -> [self forceQuitApplication: anApp].
      'Attendre' -> [nil]}
  ]
  "collage du terminal (mode 2004 : Ctrl-Maj-V d'un terminal, Ctrl-V de la page web) : les
   caractères entre Key pasteStart et pasteEnd forment un seul texte, collé dans la vue qui a le
   focus de la fenêtre active (par son application) ; rend vrai si ev en fait partie"
  handlePaste: ev [
    | c t w |
    (Key isMouse: ev) ifTrue: [^false].
    c := Key code: ev.
    pasting isNil ifTrue: [
      c = Key pasteStart ifFalse: [^false].
      pasting := WriteStream on: String new.
      ^true].
    c = Key pasteEnd ifFalse: [
      "retour chariot du terminal : fin de ligne"
      (c = 13 or: [c = 10])
        ifTrue: [pasting nextPut: (Character value: 10)]
        ifFalse: [c < 1114112 ifTrue: [pasting nextPutAll: (Utf8 encode: c)]].
      ^true].
    t := pasting contents.
    pasting := nil.
    w := self active.
    (t isEmpty or: [w isNil or: [overlay notNil]]) ifTrue: [^true].
    w isAsync
      ifTrue: [w application post: [w pasteText: t]]
      ifFalse: [w pasteText: t].
    damage := #all.
    ^true
  ]
  handleKey: ev [
    | c alt ctrl shift |
    (self dragSession notNil and: [(Key code: ev) = Key escape]) ifTrue: [^self cancelDrag].
    (self handlePaste: ev) ifTrue: [^true].
    (overlay isNil and: [self isEmergencyKey: ev]) ifTrue: [^self interruptApplication: self unresponsiveActive].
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
    self active isAsync ifTrue: [| w | w := self active. w application post: [w handleKey: ev]. ^true].
    damage isNil ifTrue: [damage := #active].
    ^self active handleKey: ev
  ]
  arrowDx: c [ c = Key left ifTrue: [^-1]. c = Key right ifTrue: [^1]. ^0 ]
  arrowDy: c [ c = Key up ifTrue: [^-1]. c = Key down ifTrue: [^1]. ^0 ]
  "fenêtre affichée sous le point (la plus haute)"
  windowAtX: x y: y [
    (self propertyAt: #mouseWindow) ifNotNil: [:w | ^w].
    fullWindow isNil ifFalse: [
      windows size to: (windows indexOf: fullWindow) + 1 by: -1 do: [:i | ((windows at: i) bounds containsX: x y: y) ifTrue: [^windows at: i]].
      ^fullWindow].
    (zoomed and: [self active notNil]) ifTrue: [^(self active bounds containsX: x y: y) ifTrue: [self active] ifFalse: [nil]].
    windows size to: 1 by: -1 do: [:i | ((windows at: i) isMinimized not and: [((windows at: i) hitsX: x y: y) and: [(self isDetached: (windows at: i)) not]]) ifTrue: [^windows at: i]].
    ^nil
  ]
  handleMouse: m [
    | w lx ly b |
    (device notNil and: [device isNative]) ifTrue: [self updateCursorFor: m].
    (m isMove and: [drag isNil]) ifTrue: [^self hoverMouse: m].
    self hideHoverTip.
    "une fenêtre soulevée suit le pointeur dans l'assistant : rien à redessiner avant le lâcher"
    drag notNil ifTrue: [(drag at: 1) == #lift ifFalse: [damage := #all]. ^self dragMouse: m].
    overlay notNil ifTrue: [
      damage := #all.
      (m isPress and: [(overlay bounds containsX: m x y: m y) not]) ifTrue: [overlay := nil. ^true].
      ^overlay handleMouse: (m translatedX: overlay bounds x negated y: overlay bounds y negated)].
    w := self propertyAt: #mouseWindow.
    (w isNil and: [m y = 0]) ifTrue: [damage := #all. ^self topBarMouse: m].
    (w isNil and: [screen isDecorating and: [m x >= (screen width - self dockColumns)]]) ifTrue: [^self dockMouse: m].
    w := self windowAtX: m x y: m y.
    w isNil ifTrue: [^self deskMouse: m].
    w == self active ifFalse: [damage := #all].
    (damage isNil and: [w == self active]) ifTrue: [damage := #active].
    m isWheel ifTrue: [^self deliverMouse: m to: w].
    lx := m x - w bounds x. ly := m y - w bounds y.
    m isPress ifTrue: [
      w == self active ifFalse: [self activate: w].
      "clic droit : la vue le reçoit d'abord (ex. sélection de l'élément visé), puis le menu"
      m isRight ifTrue: [
        (w application notNil and: [w application isUnresponsive]) ifTrue: [
          self openMenu: (self unresponsiveMenuFor: w application) atX: m x y: m y. ^true].
        w isAsync ifTrue: [| app |
          app := w application.
          app post: [| e |
            w handleMouse: (m translatedX: w bounds x negated y: w bounds y negated).
            w releaseCapture.
            e := self entries: w menuEntries forApp: app.
            "pas de menu vide (fenêtre distante : l'enfant ouvre le sien)"
            e isEmpty ifFalse: [self deferUI: [self openMenu: e atX: m x y: m y]]].
          ^true].
        w handleMouse: (m translatedX: w bounds x negated y: w bounds y negated).
        w releaseCapture.
        w menuEntries isEmpty ifFalse: [self openMenu: w menuEntries atX: m x y: m y]. ^true].
      (m isLeft and: [w isCloseX: lx y: ly]) ifTrue: [self close: w. ^true].
      (m isLeft and: [w isZoomX: lx y: ly]) ifTrue: [self toggleZoom. ^true].
      (m isLeft and: [w isMiniX: lx y: ly]) ifTrue: [self minimize: w. ^true].
      (m isLeft and: [w isTitleX: lx y: ly]) ifTrue: [
        (self canLift: w) ifTrue: [self lift: w. ^true].
        drag := Array with: #move with: w with: lx with: ly. ^true].
      (m isLeft and: [mode == #floating and: [zoomed not and: [w isCornerX: lx y: ly]]]) ifTrue: [
        drag := Array with: #resize with: w with: 0 with: 0. ^true].
      (m isLeft and: [mode == #tiling and: [zoomed not and: [w isFrameX: lx y: ly]]]) ifTrue: [
        b := self tileBoundaryAtX: m x y: m y.
        b isNil ifFalse: [drag := Array with: #tile with: (b at: 1) with: (b at: 2) with: 0. ^true]]].
    ^self deliverMouse: m to: w
  ]
  "un événement de souris pour le contenu de w (dans le processus de son application)"
  deliverMouse: m to: w [
    | lm |
    lm := m translatedX: w bounds x negated y: w bounds y negated.
    w isAsync ifTrue: [w application post: [w handleMouse: lm]. ^true].
    ^w handleMouse: lm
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
    | v w |
    tipView isNil ifTrue: [^self].
    v := tipView.
    tipView := nil.
    w := v enclosingWindow.
    (w notNil and: [w isAsync]) ifTrue: [^w application post: [v hideTip]].
    v hideTip ifTrue: [damage := #all]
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
      (quit or: [h isNil]) ifFalse: [self deferUI: [hoverPending == h ifTrue: [self applyHover: h]]]]
  ]
  applyHover: h [
    | v w |
    w := h at: 1.
    (windows includes: w) ifFalse: [^self].
    v := h at: 2.
    (tipView notNil and: [tipView ~~ v]) ifTrue: [self hideHoverTip].
    w isAsync ifTrue: [
      ^w application post: [
        v hoverX: (h at: 3) y: (h at: 4).
        self deferUI: [tipView := v tip isNil ifTrue: [nil] ifFalse: [v]]]].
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
  "--- glisser-déposer d'un objet (92-wzdrag.st) : commencé par une fenêtre, suivi par le bureau ;
   le dépôt se fait dans le processus de l'application visée, la fin dans celui de la source"
  beginDrag: aSession [ drag := Array with: #object with: aSession with: 0 with: 0. damage := #all ]
  dragSession [ ^(drag notNil and: [drag first == #object]) ifTrue: [drag at: 2] ifFalse: [nil] ]
  dragObjectMouse: m [
    | s w lx ly |
    s := drag at: 2.
    s moveToX: m x y: m y.
    m isRelease ifFalse: [^true].
    drag := nil.
    w := self windowAtX: m x y: m y.
    w isNil ifTrue: [^self finishDrag: s accepted: false].
    lx := m x - w bounds x. ly := m y - w bounds y.
    w isAsync ifTrue: [w application post: [self finishDrag: s accepted: (s dropIn: w atWindowX: lx y: ly)]. ^true].
    ^self finishDrag: s accepted: (s dropIn: w atWindowX: lx y: ly)
  ]
  finishDrag: s accepted: aBoolean [
    | src |
    src := s window.
    (src notNil and: [src isAsync]) ifTrue: [src application post: [s source dragFinished: s accepted: aBoolean]. ^true].
    s source dragFinished: s accepted: aBoolean.
    ^true
  ]
  cancelDrag [
    | s |
    s := self dragSession.
    s isNil ifTrue: [^false].
    drag := nil.
    damage := #all.
    ^self finishDrag: s accepted: false
  ]
  "libellé de l'objet glissé, à droite du pointeur"
  drawDragOn: c [
    | s w x |
    s := self dragSession.
    (s isNil or: [s x isNil]) ifTrue: [^self].
    w := (Utf8 columnsOf: s label) + 2.
    x := (s x + 1 min: screen width - w) max: 0.
    c fill: (Rect x: x y: s y width: w height: 1) attr: self theme menu.
    c text: ' ' , s label x: x y: s y attr: self theme menu
  ]
  "glissé au pixel près (écran natif, mode flottant, assistant de version 2) : l'assistant garde les
   pixels de la fenêtre et les déplace lui-même avec le pointeur ; le bureau se peint sans elle
   jusqu'au lâcher, où elle est posée à la case la plus proche de l'endroit montré"
  canLift: w [
    ^mode == #floating and: [zoomed not and: [device notNil and: [device isNative and: [device canLift]]]]
  ]
  liftedWindow [ ^self propertyAt: #lifted ]
  "cellules de w où l'on voit ce qui est dessous (écran natif : la rangée du titre hors de l'onglet,
   que compositeOn:clip: ne recopie pas), ou nil"
  seeThroughOf: w [
    | b t |
    b := w bounds. t := w tabColumns.
    (b height > 1 and: [t < b width]) ifFalse: [^nil].
    ^Rect x: b x + t y: b y width: b width - t height: 1
  ]
  lift: w [
    drag := Array with: #lift with: w with: w floatBounds with: w bounds.
    device lift: w bounds on: screen hole: (self seeThroughOf: w).
    self propertyAt: #lifted put: w.
    damage := #all
  ]
  dropLifted [
    | w r d before |
    w := self liftedWindow. r := drag at: 3. before := drag at: 4.
    self propertyAt: #lifted put: nil. drag := nil.
    device drop.
    (windows includes: w) ifTrue: [
      d := device liftDelta.
      w floatBounds: (self clampFloat: (r moveToX: r x + d first y: r y + d last))].
    self relayout.
    "ses pixels gardés à l'appui sont reposés à sa place (seul ce qui a changé est repeint)"
    ((windows includes: w) and: [w bounds width = before width and: [w bounds height = before height]])
      ifTrue: [device placeLiftedBy: w bounds left - before left dy: w bounds top - before top on: screen]
      ifFalse: [device placeLiftedBy: nil dy: nil on: screen].
    "le bureau a été peint sans elle pendant le glissé : elle seule est recomposée à sa place, avec
     son ombre (drawDamaged), au lieu de tout l'écran"
    damage := ((windows includes: w) and: [self canDrawRendered])
      ifTrue: [self propertyAt: #dropped put: w. #dropped]
      ifFalse: [#all]
  ]
  dragMouse: m [
    | kind w r t |
    kind := drag at: 1. w := drag at: 2.
    kind == #icon ifTrue: [^self dragIcon: m].
    kind == #object ifTrue: [^self dragObjectMouse: m].
    kind == #lift ifTrue: [m isRelease ifTrue: [self dropLifted]. ^true].
    m isRelease ifTrue: [
      (kind == #move and: [mode == #tiling]) ifTrue: [
        t := self windowAtX: m x y: m y.
        (t notNil and: [t ~~ w]) ifTrue: [self swapTiles: w with: t]].
      drag := nil. ^true].
    m isDrag ifFalse: [^true].
    kind == #move ifTrue: [
      mode == #floating ifTrue: [ | before |
        before := w bounds.
        w floatBounds: (self clampFloat: (w floatBounds moveToX: m x - (drag at: 3) y: m y - (drag at: 4))).
        self relayout.
        self moved: w from: before].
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
        ((s at: 3) == #appName and: [self menuStyle ~~ #bar]) ifTrue: [self openVerticalMenu].
        (s at: 3) == #menu ifTrue: [self openAppMenu: (s at: 4)].
        (s at: 3) == #window ifTrue: [self activate: (s at: 4)].
        (s at: 3) == #jobs ifTrue: [self openJobsPanel].
        ^true]].
    ^true
  ]
  "suit la taille du terminal"
  checkResize [
    | w h |
    w := device columns. h := device rows.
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
   maintenue : une rafale = une image ; mouvements de souris, survol ou glissé du même bouton avec
   les mêmes modificateurs : seul le dernier compte, la fenêtre déplacée suit le pointeur au lieu
   de prendre du retard) ; au plus
   MaxBatchMicros de traitement d'affilée, pour que l'écran suive quand même. Un autre événement lu
   d'avance attend l'image suivante (pendingEvent) : une suite de touches différentes garde une
   image par touche. Rien n'est lu d'avance après un événement qui fait quitter le bureau (les
   touches suivantes vont au REPL)."
  dispatchPending: first [
    | ev start t next |
    first < 0 ifTrue: [^self endOfInput: first].
    ev := first.
    start := Delay clock.
    [(self isMotion: ev) and: [device inputReady]] whileTrue: [
      next := device readEvent.
      (next >= 0 and: [next ~= Key signal and: [self motion: next continues: ev]]) ifFalse: [pendingEvent := next. ^self dispatchOne: ev].
      ev := next].
    [self dispatchOne: ev.
     (quit or: [(Delay clock - start) >= MaxBatchMicros or: [device inputReady not]]) ifTrue: [^self].
     next := device readEvent.
     next = ev] whileTrue.
    next < 0 ifTrue: [^self endOfInput: next].
    pendingEvent := next
  ]
  log: aSymbol event: ev [
    InputLog isNil ifFalse: [InputLog add: {aSymbol. Delay clock. ev \\ 16777216. self active isNil ifTrue: [nil] ifFalse: [self active title].
      (lastTarget isNil ifTrue: [nil] ifFalse: [lastTarget busyState]). self inputBlocked.
      (self activeApplication isNil ifTrue: [nil] ifFalse: [self activeApplication busyState])}]
  ]
  "fin de l'entrée : quitter, après ce qui est gardé pour une application occupée"
  endOfInput: ev [
    inputEnded := true.
    (held isEmpty and: [self inputBlocked not]) ifTrue: [^quit := true].
    self hold: ev
  ]
  "garde ev derrière une application occupée ; la garde (watchdogLoop) doit veiller tant que des
   événements attendent : un bloc discret (postQuiet:, minuterie) ne la réveille pas, et sans elle
   l'événement attendait le suivant (Ctrl-R gardé pendant la minuterie du débogueur, puis livré
   avec la touche d'après, avant la fin du redémarrage)"
  hold: ev [
    held add: ev.
    self wakeWatchdog
  ]
  dispatchOne: ev [
    self log: #in event: ev.
    (self shouldHold: ev) ifTrue: [^self hold: ev].
    "un événement du bureau qui passe devant ce qui est gardé (application qui ne répond pas)"
    self deliver: ev overtaking: held notEmpty
  ]
  deliver: ev [ ^self deliver: ev overtaking: false ]
  deliver: ev overtaking: overtaking [
    | t app comp |
    self log: #deliver event: ev.
    ev < 0 ifTrue: [^quit := true].
    t := Delay clock.
    app := self activeApplication.
    comp := self isCompositorEvent: ev.
    self dispatch: ev.
    comp
      ifTrue: [
        "l'utilisateur est passé à une autre application (clic, F8…) : on ne l'attend plus, et ce
         qui était gardé pour elle est abandonné"
        self activeApplication ~~ app ifTrue: [
          (overtaking and: [held notEmpty]) ifTrue: [
            message := held size printString , ' événement(s) abandonné(s) : ' , (lastTarget isNil ifTrue: ['?'] ifFalse: [lastTarget appName]) , ' était occupée'.
            damage := #all.
            held := OrderedCollection new].
          lastTarget := nil]]
      ifFalse: [
        "l'application qui a reçu l'événement (elle peut ouvrir une fenêtre, changer le focus…)"
        (app notNil and: [app isAsync]) ifTrue: [lastTarget := app]].
    stats noteEvent: Delay clock - t
  ]
  "--- saisie d'avance : tant que l'application de la fenêtre active est occupée, les événements qui
   lui reviennent sont gardés, puis distribués dans l'ordre quand elle est libre, à la fenêtre alors
   active (comme une interface qui traite les touches une à une : une touche tapée pendant
   l'ouverture d'une fenêtre va à cette fenêtre) ; ceux du bureau (ses raccourcis, la barre du
   haut, les cadres, une autre fenêtre) passent tout de suite : le bureau reste utilisable"
  held [ ^held ]
  activeAppBusy [ | w | w := self active. ^w notNil and: [w isAsync and: [w application isBusy]] ]
  "la dernière application servie travaille encore"
  lastTargetBusy [ ^lastTarget notNil and: [lastTarget isAsync and: [lastTarget isBusy]] ]
  inputBlocked [ ^self activeAppBusy or: [self lastTargetBusy] ]
  "depuis combien de temps (µs) l'application qui bloque la saisie travaille sur son bloc en cours"
  blockedMicros [
    | w a b |
    a := 0. b := 0.
    w := self active.
    (w notNil and: [w isAsync and: [w application isBusy]]) ifTrue: [a := w application busyMicros].
    self lastTargetBusy ifTrue: [b := lastTarget busyMicros].
    ^a max: b
  ]
  "tout reste dans l'ordre ; seuls les événements du bureau passent devant une application qui ne
   répond pas (occupée depuis UnresponsiveMicros)"
  shouldHold: ev [
    (held isEmpty and: [self inputBlocked not]) ifTrue: [^false].
    self inputBlocked ifFalse: [^true].
    ^(self blockedMicros >= UnresponsiveMicros and: [self isCompositorEvent: ev]) not
  ]
  isCompositorEvent: ev [
    | m w lx ly |
    "un menu, une invite ou le lanceur du bureau ouverts : tout leur revient ; Ctrl-C de secours"
    overlay notNil ifTrue: [^true].
    (self isEmergencyKey: ev) ifTrue: [^true].
    (Key isMouse: ev) ifFalse: [^(self keymap lookup: (KeyChord fromEvent: ev)) notNil].
    m := MouseEvent from: ev.
    (drag notNil or: [m y = 0]) ifTrue: [^true].
    w := self windowAtX: m x y: m y.
    (w isNil or: [w ~~ self active]) ifTrue: [^true].
    (m isPress and: [m isRight and: [w application notNil and: [w application isUnresponsive]]]) ifTrue: [^true].
    lx := m x - w bounds x. ly := m y - w bounds y.
    ^m isPress and: [(w isCloseX: lx y: ly) or: [(w isTitleX: lx y: ly) or: [(w isCornerX: lx y: ly) or: [w isFrameX: lx y: ly]]]]
  ]
  "un événement gardé par tour de boucle (une image par événement, comme sans file) ; devant une
   application qui ne répond plus, ceux du bureau en tête de file passent"
  drainHeld [ self canDrain ifTrue: [self deliver: held removeFirst] ]
  canDrain [
    held isEmpty ifTrue: [^false].
    self inputBlocked ifFalse: [^true].
    ^self blockedMicros >= UnresponsiveMicros and: [self isCompositorEvent: held first]
  ]
  "garde : réveille le compositeur toutes les 250 ms tant que des événements attendent (une
   application peut cesser de répondre sans que rien d'autre ne le réveille)"
  "titres et barre d'état suivent les applications qui ne répondent plus (ou de nouveau)"
  noteUnresponsiveChange [
    | now |
    now := (applications select: [:a | a isUnresponsive]) asArray.
    now = ((self propertyAt: #unresponsive) ifNil: [#()]) ifTrue: [^self].
    self propertyAt: #unresponsive put: now.
    self deferUI: [damage := #all]
  ]
  "rien à surveiller : aucune application occupée (bloc en cours ou en file), rien de gardé, aucune
   marquée comme ne répondant pas"
  watchdogIdle [
    held isEmpty ifFalse: [^false].
    (applications anySatisfy: [:a | a isBusy]) ifTrue: [^false].
    ^((self propertyAt: #unresponsive) ifNil: [#()]) isEmpty
  ]
  "au repos, la garde dort jusqu'à ce qu'une application reçoive un bloc (post:, sync:) : un bureau
   inactif ne se réveille pas 4 fois par seconde. Le drapeau est posé avant le test : un signal
   arrivé entre les deux est compté par le sémaphore (au pire un tour de plus)"
  watchdogWait [
    watchdogSleeping := true.
    self watchdogIdle ifTrue: [watchdogSem wait].
    watchdogSleeping := false.
    (Delay forMilliseconds: 250) wait
  ]
  wakeWatchdog [
    watchdogSleeping == true ifTrue: [watchdogSleeping := false. watchdogSem signal]
  ]
  isWatchdogSleeping [ ^watchdogSleeping == true ]
  watchdogLoop [
    [quit] whileFalse: [
      self watchdogWait.
      "une application qui ne répond plus passe à la priorité des calculs : elle partage le
       processeur avec eux au lieu de le prendre"
      applications do: [:a | (a isBusy and: [a busyMicros >= UnresponsiveMicros]) ifTrue: [a demote]].
      self noteUnresponsiveChange.
      held isEmpty ifFalse: [device wakeUp]]
  ]
  isPlainMove: ev [ ^(Key isMouse: ev) and: [(MouseEvent from: ev) isMove] ]
  "mouvement de la souris : survol, ou glissé bouton enfoncé"
  isMotion: ev [ ^(Key isMouse: ev) and: [(MouseEvent from: ev) isDrag] ]
  "next prend la suite du mouvement ev : même bouton (ou aucun), mêmes modificateurs"
  motion: next continues: ev [
    | m n |
    (self isMotion: next) ifFalse: [^false].
    m := MouseEvent from: ev. n := MouseEvent from: next.
    ^m button = n button and: [m mods = n mods]
  ]
  run [
    | old ev fallback prio slice |
    old := Current.
    Current := self.
    uiProcess := Processor activeProcess.
    prio := uiProcess priority.
    uiProcess priority: Desktop compositorPriority.
    uiProcess environment at: #interface put: true.
    slice := Processor timeSlice: Processor defaultTimeSlice.
    "SIGINT hors d'une évaluation (kill -INT) : message, puis le bureau continue là où il était"
    fallback := UserInterrupt fallback: [:e | self message: 'Interrupted'. nil].
    "raccourcis de l'utilisateur (~/.st/keys.st), une fois par lancement du bureau"
    (Keymap loadUserBindings) ifNotNil: [:err | message := 'keys.st : ' , err].
    [I18n loadPreferences] on: Error do: [:err | message := 'UI language: ' , err messageText].
    "les applications déjà là prennent leur processus"
    applications do: [:a | a startProcess].
    "file jobs of the domain: top-bar indicator, questions while their panel is closed"
    (self respondsTo: #startJobsWatcher) ifTrue: [[self startJobsWatcher] on: Error do: [:e | e return: nil]].
    watchdogSem := Semaphore new.
    watchdogSleeping := false.
    watchdog := [self watchdogLoop] forkAt: Desktop compositorPriority + 1.
    watchdog name: 'garde du bureau'.
    ^[Transcript redirectTo: transcript during: [self loop]]
      ensure: [
        watchdog isNil ifFalse: [watchdog terminate. watchdog := nil].
        InputLog isNil ifFalse: [
          Process allProcesses do: [:p | | c n |
            InputLog add: {#process. p name. p priority}.
            c := p == Processor activeProcess ifTrue: [nil] ifFalse: [p frameContext]. n := 0.
            [c notNil and: [n < 25]] whileTrue: [InputLog add: {#frame. c label}. c := c sender. n := n + 1]]].
        applications do: [:a | a stopProcess].
        (self respondsTo: #unwatchJobs) ifTrue: [self unwatchJobs].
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
    device enter.
    [screen invalidate.
     damage := #all.
     [quit] whileFalse: [| ev t |
       stats noteLoop.
       InputLog isNil ifFalse: [InputLog add: {#loop. Delay clock. held size}].
       self runDeferred.
       self drainHeld.
       self checkResize.
       t := Delay clock.
       self refresh.
       stats noteFrame: Delay clock - t.
       "un signal (SIGWINCH…) réveille l'attente : on refait un tour (taille relue, redessin) ; fin de
        l'entrée gardée derrière une application occupée : on la laisse finir"
       self canDrain ifFalse: [
       inputEnded == true
         ifTrue: [quit ifFalse: [(Delay forMilliseconds: 10) wait]]
         ifFalse: [
           pendingEvent isNil
             ifTrue: [ev := device readEventOrSignal]
             ifFalse: [ev := pendingEvent. pendingEvent := nil].
           ev = Key signal ifFalse: [self dispatchPending: ev]]]]]
      ensure: [
        hoverProc isNil ifFalse: [hoverProc terminate. hoverProc := nil].
        device leave.
        Smalltalk interruptKey: key]
  ]
]

Eval [ Desktop initWakeCapability ]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: ActionSet Ansi Application Array Attr BlockClosure Canvas Capability Character Delay DragSession
  Error I18n IdentitySet Key KeyChord KeyDispatcher KeyLayer Keymap LineInput LowSpaceWatcher MouseEvent
  NativeCellDevice Object OrderedCollection PopupMenu Process Processor Rect Screen Semaphore SharedQueue
  Smalltalk String Terminal TextView Theme Transcript UserInterrupt Utf8 View WriteStream"
