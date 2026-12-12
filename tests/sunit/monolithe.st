"IHM native, étape 8 : le bureau natif Monolithe (st/kernel/93-desktopmonolithe.st) : cadre des
 fenêtres, barre des menus, Dock, icônes du bureau, barres de défilement, menus verticaux et détachés,
 Préférences ; décorations coupées par ce qui les recouvre"
TestCase subclass: DecorationCoverTest [
  testRectWithout [
    | r |
    r := Rect x: 0 y: 0 width: 10 height: 10.
    (self expect: (r without: (Rect x: 20 y: 0 width: 2 height: 2)) asArray) to equal: {r}.
    (self expect: (r without: (Rect x: -1 y: -1 width: 12 height: 12)) isEmpty) to beTrue.
    (self expect: (r without: (Rect x: 4 y: 4 width: 2 height: 2)) size) to equal: 4.
    (self expect: ((r without: (Rect x: 4 y: 4 width: 2 height: 2)) inject: 0 into: [:a :k | a + k area])) to equal: 96.
    (self expect: (r without: (Rect x: 0 y: 0 width: 10 height: 3)) asArray) to equal: {Rect x: 0 y: 3 width: 10 height: 7}
  ]
  "une fenêtre posée sur une décoration n'en laisse que la partie visible"
  testCoverKeepsTheVisiblePart [
    | s buf |
    s := Screen width: 20 height: 4. s collectDecorations.
    (Canvas on: s) decorate: #wtitle rect: (Rect x: 0 y: 1 width: 20 height: 1) data: #('a' true true).
    buf := Screen width: 4 height: 3. buf collectDecorations.
    s blit: buf x: 8 y: 0 clip: s bounds.
    (self expect: (s decorations collect: [:d | d at: 3]) asArray)
      to equal: {Rect x: 0 y: 1 width: 8 height: 1. Rect x: 12 y: 1 width: 8 height: 1}.
    (self expect: (s decorations allSatisfy: [:d | (d at: 2) = (Rect x: 0 y: 1 width: 20 height: 1)])) to beTrue
  ]
]

TestCase subclass: NativeDesktopTest [
  | device desktop |
  NativeDesktopTest class >> defaultTimeoutMs [ ^600000 ]
  setUp [
    device := NativeCellDevice on: DisplaySession simulated settings: UiSettings new.
    device openTitle: 'essai' columns: 70 rows: 24.
    desktop := Desktop on: (Screen width: 70 height: 24).
    desktop device: device
  ]
  tearDown [ device close. Theme current scrollSide: #right ]
  kinds [ ^(desktop screen decorations collect: [:d | d first]) asSet ]
  click: x y: y [
    desktop handleMouse: (MouseEvent from: (MouseEvent encode: 0 action: 0 x: x y: y mods: 0)).
    desktop handleMouse: (MouseEvent from: (MouseEvent encode: 0 action: 1 x: x y: y mods: 0))
  ]
  "au terminal, aucune décoration et ni Dock ni icônes"
  testTerminalDesktopIsUnchanged [
    | d |
    d := Desktop on: (Screen width: 70 height: 24).
    d draw.
    (self expect: d screen isDecorating) to beFalse.
    (self expect: d isNative) to beFalse.
    (self expect: d menuStyle) to equal: #bar.
    (self expect: d deskAttr) to equal: (Attr fg: 8)
  ]
  testBarsDockAndIcons [
    desktop draw.
    (self expect: (#(#menubar #dock #deskicon) allSatisfy: [:k | self kinds includes: k])) to beTrue.
    (self expect: (desktop screen decorations select: [:d | d first == #deskicon]) size) to equal: Desktop defaultDeskIcons size.
    "le fond du bureau : le fond 8, aux couleurs du bureau"
    (self expect: ((device theme cellColors: desktop deskAttr) at: 2)) to equal: (device theme color: #deskA)
  ]
  "une fenêtre : titre, deux côtés, barre de redimensionnement ; case plein écran seulement ici"
  testWindowFrame [
    | w ds |
    w := desktop open: (TextView new text: 'bonjour'; yourself) title: 'Essai'.
    desktop draw.
    ds := desktop screen decorations select: [:d | #(#wtitle #wframe) includes: d first].
    (self expect: (ds collect: [:d | d first]) asArray) to equal: #(#wtitle #wframe #wframe #wframe).
    (self expect: (ds first at: 4)) to equal: #('Essai' true true).
    (self expect: (w isZoomX: w bounds width - 5 y: 0)) to beTrue.
    (self expect: (w isTitleX: w bounds width - 5 y: 0)) to beFalse.
    self click: w bounds x + w bounds width - 5 y: w bounds y.
    (self expect: desktop isZoomed) to beTrue
  ]
  useAssistantVersion: v [
    device close.
    device := NativeCellDevice on: (DisplaySession simulated: v) settings: UiSettings new.
    device openTitle: 'essai' columns: 70 rows: 24.
    desktop := Desktop on: (Screen width: 70 height: 24).
    desktop device: device
  ]
  "un événement de souris en pixels, passé par le périphérique (qui note appui et relâchement en
   pixels) puis donné au bureau en cellules"
  pixelMouse: action x: px y: py [
    | ev |
    device handle: (MouseEvent encode: 0 action: action x: px y: py mods: 0).
    [device inputReady] whileTrue: [ev := device readEvent. (Key isMouse: ev) ifTrue: [desktop handleMouse: (MouseEvent from: ev)]]
  ]
  "glissé au pixel près (assistant de version 2) : la fenêtre saisie par son titre est soulevée, le
   bureau se peint sans elle et ne repeint rien pendant le glissé ; au lâcher, elle est posée à la
   case la plus proche du déplacement en pixels, et l'image est celle d'un repeint complet"
  testWindowLiftFollowsThePointerAndDrops [
    | w r cw ch px py before during |
    desktop mode: #floating.
    w := desktop open: (TextView new text: (self texte: 30); yourself) title: 'Soulevée'.
    w floatBounds: (Rect x: 10 y: 5 width: 30 height: 10).
    desktop relayout. desktop refresh.
    (self expect: device canLift) to beTrue.
    before := DisplaySimulator checksumOf: device painter form.
    cw := device painter cellWidth. ch := device painter cellHeight.
    px := (w bounds x + 4) * cw + 2. py := w bounds y * ch + 3.
    self pixelMouse: 0 x: px y: py.
    (self expect: desktop liftedWindow) to beIdenticalTo: w.
    desktop refresh.
    during := DisplaySimulator checksumOf: device painter form.
    (self expect: during = before) to beFalse.
    (self expect: device session remoteChecksum) to equal: during.
    "le glissé : ni composition ni peinture (le bureau sans la fenêtre ne change pas)"
    {{5. 3}. {17. 9}. {31. 25}. {2 * cw + 2. 3 * ch + 4}} do: [:d |
      self pixelMouse: 2 x: px + d first y: py + d last.
      desktop refresh.
      (self expect: (DisplaySimulator checksumOf: device painter form)) to equal: during].
    self pixelMouse: 1 x: px + (2 * cw) + 2 y: py + (3 * ch) + 4.
    (self expect: desktop liftedWindow) to beNil.
    desktop refresh.
    r := w floatBounds.
    (self expect: {r x. r y}) to equal: #(12 8).
    (self expect: device session remoteChecksum) to equal: (DisplaySimulator checksumOf: device painter form).
    (self expect: (DisplaySimulator checksumOf: device painter form)) to equal: self fullRepaintChecksum
  ]
  "un déplacement de moins d'une demi-cellule ne bouge pas la fenêtre ; au terminal, rien n'est soulevé"
  testWindowLiftRoundsToTheNearestCell [
    | w d |
    desktop mode: #floating.
    w := desktop open: (TextView new text: 'bonjour'; yourself) title: 'Essai'.
    w floatBounds: (Rect x: 10 y: 5 width: 20 height: 6).
    desktop relayout. desktop refresh.
    self pixelMouse: 0 x: (w bounds x + 3) * device painter cellWidth y: w bounds y * device painter cellHeight + 1.
    self pixelMouse: 1 x: (w bounds x + 3) * device painter cellWidth + (device painter cellWidth // 2 - 1) y: w bounds y * device painter cellHeight + 1.
    (self expect: {w floatBounds x. w floatBounds y}) to equal: #(10 5).
    d := Desktop on: (Screen width: 70 height: 24).
    d mode: #floating.
    w := d open: (TextView new text: 'bonjour'; yourself) title: 'Essai'.
    d draw.
    d handleMouse: (MouseEvent from: (MouseEvent encode: 0 action: 0 x: w bounds x + 3 y: w bounds y mods: 0)).
    (self expect: d liftedWindow) to beNil
  ]
  mouse: action x: x y: y [ desktop handleMouse: (MouseEvent from: (MouseEvent encode: 0 action: action x: x y: y mods: 0)) ]
  "image complète repeinte (toutes les cellules, puis les décorations dessus) : son empreinte"
  fullRepaintChecksum [
    desktop screen invalidate. desktop invalidate. desktop refresh.
    ^DisplaySimulator checksumOf: device painter form
  ]
  texte: n [ | s | s := WriteStream on: String new. 1 to: n do: [:i | s nextPutAll: 'ligne ' , i printString , ' du texte'; nl]. ^s contents ]
  "déplacement d'une fenêtre : l'image déjà peinte est décalée (bitblt, ici et dans l'assistant) ;
   le résultat est celui d'un repeint complet, fenêtre au-dessus d'une autre, sous une autre, avec
   le curseur du texte, en pas de toutes les directions ; un pas d'une cellule ne repeint qu'une
   bande"
  testWindowMoveByBitBltEqualsFullRepaint [
    | dessous dessus moves x y |
    "un assistant de version 1 (sans lift) : la fenêtre glissée suit les cellules, par bitblt"
    self useAssistantVersion: 1.
    desktop mode: #floating.
    dessous := desktop open: (TextView new text: (self texte: 30); yourself) title: 'Dessous'.
    dessous floatBounds: (Rect x: 4 y: 3 width: 30 height: 12).
    dessus := desktop open: (TextView new text: (self texte: 30); yourself) title: 'Dessus'.
    dessus floatBounds: (Rect x: 20 y: 6 width: 28 height: 10).
    desktop relayout. desktop refresh.
    moves := #(#(1 0) #(1 1) #(0 1) #(-2 0) #(3 -1) #(-1 -1) #(0 -2) #(5 0)).
    x := dessus bounds x + 3. y := dessus bounds y.
    self mouse: 0 x: x y: y. desktop refresh.
    moves do: [:d |
      x := x + d first. y := y + d last.
      self mouse: 2 x: x y: y.
      desktop refresh.
      (d first abs + d last abs) = 1 ifTrue: [(self expect: desktop screen lastCells < (dessus bounds area // 4)) to beTrue].
      (self expect: device session remoteChecksum) to equal: (DisplaySimulator checksumOf: device painter form)].
    self mouse: 1 x: x y: y. desktop refresh.
    "la fenêtre de dessous, glissée sous l'autre (elle passe devant en étant activée)"
    x := dessous bounds x + 3. y := dessous bounds y.
    self mouse: 0 x: x y: y. desktop refresh.
    #(#(2 0) #(0 1) #(1 1)) do: [:d | x := x + d first. y := y + d last. self mouse: 2 x: x y: y. desktop refresh].
    self mouse: 1 x: x y: y. desktop refresh.
    (self expect: device session remoteChecksum) to equal: (DisplaySimulator checksumOf: device painter form).
    (self expect: (DisplaySimulator checksumOf: device painter form)) to equal: self fullRepaintChecksum.
    (self expect: device session remoteChecksum) to equal: (DisplaySimulator checksumOf: device painter form)
  ]
  "au terminal (pas d'image), le déplacement ne décale rien"
  testWindowMoveOnTheTerminalRepaints [
    | d w |
    d := Desktop on: (Screen width: 70 height: 24).
    d mode: #floating.
    w := d open: (TextView new text: 'bonjour'; yourself) title: 'Essai'.
    d draw. d screen render.
    d moved: w from: (w bounds translateX: -1 y: 0).
    d screen render.
    (self expect: d screen lastCells) to equal: 0
  ]
  "les icônes sont sur la grille ; une icône glissée se pose sur la case libre la plus proche"
  testIconsOnTheGrid [
    | i slots |
    desktop draw.
    slots := desktop gridSlots.
    desktop deskIcons doWithIndex: [:k :n | (self expect: {k column. k row}) to equal: (slots at: n)].
    i := desktop deskIcons first.
    desktop handleMouse: (MouseEvent from: (MouseEvent encode: 0 action: 0 x: i column y: i row mods: 0)).
    desktop handleMouse: (MouseEvent from: (MouseEvent encode: 0 action: 2 x: 20 y: 9 mods: 0)).
    (self expect: i column) to equal: 20.
    desktop handleMouse: (MouseEvent from: (MouseEvent encode: 0 action: 1 x: 20 y: 9 mods: 0)).
    (self expect: (slots includes: {i column. i row})) to beTrue.
    (self expect: ((desktop deskIcons reject: [:o | o == i]) allSatisfy: [:o | o column ~= i column or: [o row ~= i row]])) to beTrue
  ]
  "icônes libres : l'icône reste où on la lâche ; « Aligner » la remet sur la grille"
  testFreeIcons [
    | i |
    device useSettings: (UiSettings new icons: #free; yourself).
    desktop draw.
    i := desktop deskIcons first.
    desktop handleMouse: (MouseEvent from: (MouseEvent encode: 0 action: 0 x: i column y: i row mods: 0)).
    desktop handleMouse: (MouseEvent from: (MouseEvent encode: 0 action: 2 x: 21 y: 9 mods: 0)).
    desktop handleMouse: (MouseEvent from: (MouseEvent encode: 0 action: 1 x: 21 y: 9 mods: 0)).
    (self expect: {i column. i row}) to equal: #(21 9).
    desktop alignIcons.
    (self expect: {i column. i row}) to equal: desktop gridSlots first
  ]
  "un clic sur une icône l'ouvre (la corbeille le dit)"
  testClickOpensIcon [
    | t |
    desktop draw.
    t := desktop deskIcons detect: [:i | i target isNil].
    self click: t column + 1 y: t row + 1.
    (self expect: desktop message) to equal: (I18n ui: 'La corbeille est vide')
  ]
  "Dock : le lanceur puis une tuile par fenêtre ; un clic ramène la fenêtre"
  testDock [
    | a b tiles |
    a := desktop open: TextView new title: 'Un'.
    b := desktop open: TextView new title: 'Deux'.
    tiles := desktop dockTiles.
    (self expect: (tiles collect: [:t | t at: 6]) asArray) to equal: {#launcher. a. b}.
    (self expect: (tiles last at: 5)) to beTrue.
    self click: (tiles at: 2) first + 1 y: 23.
    (self expect: desktop active) to beIdenticalTo: a
  ]
  "menus verticaux : plus de menus dans la barre ; Détacher à la fin de chaque menu"
  testVerticalMenusAndTearOff [
    | w es |
    device useSettings: (UiSettings new menus: #vertical; yourself).
    (self expect: desktop menuStyle) to equal: #vertical.
    (self expect: (desktop topBarSegments anySatisfy: [:s | (s at: 3) == #menu])) to beFalse.
    es := desktop tearOffEntries: {'Copier' -> [nil]} named: 'Edit' for: nil.
    (self expect: es size) to equal: 2.
    (self expect: es last key) to equal: (I18n ui: '» Détacher')
  ]
  "un menu détaché : une fenêtre dont les entrées agissent"
  testTornMenu [
    | n w v |
    n := 0.
    w := desktop open: (TornMenu on: [{'Un' -> [n := n + 1]. 'Deux' -> #disabled}]) title: 'Menu'.
    v := w content.
    (self expect: v preferredHeight) to equal: 2.
    v run: 1. v run: 2.
    (self expect: n) to equal: 1.
    (self expect: (v handleKey: $U value)) to beTrue.
    (self expect: n) to equal: 2.
    desktop draw.
    (self expect: (self kinds includes: #menu)) to beTrue
  ]
  "les Préférences s'appliquent : nouveau thème, barres de défilement à gauche"
  testApplySettings [
    | s |
    s := UiSettings new variant: #nuit; scrollSide: #left; yourself.
    desktop applyUiSettings: s.
    (self expect: device settings variant) to equal: #nuit.
    (self expect: device theme variant) to equal: #nuit.
    (self expect: Theme current scrollSide) to equal: #left.
    (self expect: device readEvent) to equal: Key signal
  ]
  "un plus grand code : des cellules plus grandes, moins de colonnes"
  testCodeSizeChangesTheGrid [
    | c |
    c := device columns.
    device useSettings: (UiSettings new codeSize: 24; yourself).
    (self expect: device columns) to beLessThan: c
  ]
]

TestCase subclass: ScrollSideTest [
  tearDown [ Theme current scrollSide: #right ]
  scroller [
    | v sv |
    v := Vertical new.
    1 to: 30 do: [:i | v add: (Label text: 'ligne ' , i printString) size: (Constraint fixed: 1)].
    sv := ScrollView on: v.
    sv bounds: (Rect x: 0 y: 0 width: 20 height: 6).
    ^sv
  ]
  draw: sv [ | s | s := Screen width: 20 height: 6. s collectDecorations. sv drawOn: (Canvas on: s). ^s ]
  testRightByDefault [
    | sv s |
    sv := self scroller.
    s := self draw: sv.
    (self expect: sv barX) to equal: 19.
    (self expect: (s decorations first at: 2)) to equal: (Rect x: 19 y: 0 width: 1 height: 6).
    (self expect: (s decorations first at: 4)) to equal: sv thumb
  ]
  testLeftSide [
    | sv s |
    Theme current scrollSide: #left.
    sv := self scroller.
    sv layout.
    s := self draw: sv.
    (self expect: sv barX) to equal: 0.
    (self expect: sv child bounds x) to equal: 1.
    (self expect: (s decorations first at: 2)) to equal: (Rect x: 0 y: 0 width: 1 height: 6).
    (self expect: ((s lineAt: 0) startsWith: '█')) to beTrue
  ]
  "un clic sur la barre amène le contenu à cet endroit"
  testClickOnTheBar [
    | sv |
    sv := self scroller.
    sv handleMouse: (MouseEvent from: (MouseEvent encode: 0 action: 0 x: 19 y: 5 mods: 0)).
    (self expect: sv offsetY) to equal: sv maxOffsetY.
    (self expect: (sv viewAtX: 19 y: 2)) to beIdenticalTo: sv
  ]
  testMenuDecoration [
    | m s d |
    m := PopupMenu entries: {'Ouvrir (F3)' -> [nil]. 'Plus' -> {'a' -> [nil]}. 'Rien' -> #disabled}.
    m select: 2.
    s := Screen width: 30 height: 8. s collectDecorations.
    m drawOn: ((Canvas on: s) sub: m bounds).
    d := s decorations first.
    (self expect: d first) to equal: #menu.
    (self expect: (d at: 4) first) to equal: {{'Ouvrir (F3)'. #item. false}. {'Plus'. #sub. true}. {'Rien'. #disabled. false}}
  ]
]

TestCase subclass: DesktopLookTest [
  DesktopLookTest class >> defaultTimeoutMs [ ^600000 ]
  "empreinte des décorations du bureau dans les trois variantes (à reprendre si le look change exprès)"
  testFingerprint [
    | h decos |
    h := 0.
    decos := {
      {#wtitle. Rect x: 0 y: 0 width: 30 height: 1. #('Fenêtre' true true)}.
      {#wtitle. Rect x: 0 y: 0 width: 30 height: 1. #('Fenêtre' false false)}.
      {#wframe. Rect x: 0 y: 0 width: 30 height: 1. #(#bottom true)}.
      {#wframe. Rect x: 0 y: 0 width: 1 height: 4. #(#left true)}.
      {#wframe. Rect x: 0 y: 0 width: 1 height: 4. #(#right true)}.
      {#scroll. Rect x: 0 y: 0 width: 1 height: 4. #(1 2)}.
      {#menu. Rect x: 0 y: 0 width: 20 height: 4. {{{'Ouvrir (F3)'. #item. false}. {'Plus'. #sub. true}}. false. false}}.
      {#menubar. Rect x: 0 y: 0 width: 30 height: 1. {{{0. 3. #main. ' ≡ '. false}. {3. 8. #appName. ' Shell '. false}. {11. 7. #menu. ' File '. false}. {18. 12. #window. ' 1:Shell '. true}}. 'flottant'}}.
      {#dock. Rect x: 0 y: 0 width: 30 height: 1. {{{0. 10. #logo. 'Lanceur'. false}. {10. 9. #shell. 'Shell'. true}}. 'message'}}.
      {#deskicon. Rect x: 0 y: 0 width: 10 height: 3. #(#trash 'Corbeille' false)}.
      {#deskicon. Rect x: 0 y: 0 width: 10 height: 3. #(#disk 'Disque' true)}}.
    #(#platine #nuit #gem) do: [:v | | p |
      p := CellPainter theme: (MonolitheTheme settings: (UiSettings new variant: v; yourself)).
      decos do: [:e | | s |
        s := Screen width: 30 height: 4. s collectDecorations.
        (Canvas on: s) fill: s bounds attr: Attr plain.
        (Canvas on: s) decorate: e first rect: (e at: 2) data: (e at: 3).
        p paint: s.
        h := (h * 31 + (DisplaySimulator checksumOf: (p form copyRect: (p pixelsOf: (e at: 2))))) \\ 4294967296]].
    (self expect: h) to equal: 1073458771
  ]
]

"décorations venues d'une autre VM : vérifiées, refusées en entier si une seule est mal formée"
TestCase subclass: RemoteDecorationCheckTest [
  bounds [ ^Rect x: 0 y: 0 width: 20 height: 5 ]
  good [ ^{#button. #(1 1 6 1). #(1 1 6 1). #('OK' #normal #button)} ]
  testRoundTrip [
    | s list |
    s := Screen width: 20 height: 5. s collectDecorations.
    (Canvas on: s) decorate: #button rect: (Rect x: 1 y: 1 width: 6 height: 1) data: #('OK' #normal #button).
    (Canvas on: s) decorate: #menu rect: (Rect x: 8 y: 0 width: 10 height: 4) data: {{{'Un (F1)'. #item. true}}. false. false}.
    list := PixelLook encode: s decorations.
    (self expect: (PixelLook decode: list in: self bounds) asArray) to equal: s decorations asArray
  ]
  testRejected [
    #( #(#button #(1 1 6 1) #(1 1 6 1) #(42 #normal #button))
       #(#dock #(0 0 20 1) #(0 0 20 1) #(#() 'x'))
       #(#button #(1 1 6 1) #(15 1 6 1) #('OK' #normal #button))
       #(#check #(1 1 3 1) #(1 1 3 1) #(1 #normal))
       #(#progress #(0 0 9 1) #(0 0 9 1) #(2000 0))
       #(#wframe #(0 0 1 4) #(0 0 1 4) #(#top true))
       #(#menu #(0 0 9 4) #(0 0 9 4) #(#(#('a' #autre false)) false false))
       #(#button #(1 1 6 1)) ) do: [:bad |
      (self expect: (PixelLook decode: {self good. bad} in: self bounds)) to beNil].
    (self expect: (PixelLook decode: 'pas une liste' in: self bounds)) to beNil.
    (self expect: (PixelLook decode: {self good} in: self bounds) size) to equal: 1
  ]
]
