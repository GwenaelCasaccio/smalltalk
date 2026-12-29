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
  "animations courtes (épique #522, étape 11) : images intermédiaires entre l'avant et l'après d'une
   zone, puis l'image finale, la même qu'animations coupées ; coupées par le réglage du système, par
   la préférence et avec un assistant simulé"
  testMenuOpeningIsAnimatedWithTheSameFinalImage [
    | plain animated n |
    desktop refresh.
    desktop openMenu: {'Un' -> [nil]. 'Deux' -> [nil]} atX: 10 y: 5.
    desktop refresh.
    (self expect: device framesShown) to equal: 0.
    plain := device session remoteChecksum.
    self click: 60 y: 20.
    desktop refresh.
    device forceMotion: true.
    desktop openMenu: {'Un' -> [nil]. 'Deux' -> [nil]} atX: 10 y: 5.
    desktop refresh.
    n := device framesShown.
    (self expect: n) to equal: device motionFrames - 1.
    animated := device session remoteChecksum.
    (self expect: animated) to equal: plain.
    self click: 60 y: 20.
    desktop refresh.
    device session echo: #(#motion 1).
    device session sync.
    desktop openMenu: {'Un' -> [nil]. 'Deux' -> [nil]} atX: 10 y: 5.
    desktop refresh.
    (self expect: device framesShown) to equal: n
  ]
  "chaque genre compose une image qui n'est ni l'avant ni l'après ; la dernière est l'après"
  testMotionFramesBlendBeforeAndAfter [
    | b a |
    b := Form width: 40 height: 20 color: 16r000000.
    a := Form width: 40 height: 20 color: 16rFFFFFF.
    {{#reveal. Rect x: 0 y: 0 width: 5 height: 1}. {#wipe. Rect x: 0 y: 0 width: 5 height: 1. #right}.
     {#wipe. Rect x: 0 y: 0 width: 5 height: 1. #left}. {#slide. Rect x: 0 y: 0 width: 5 height: 1}} do: [:m | | f s |
      f := device motion: m frame: 3 of: 6 before: b after: a area: (Rect x: 0 y: 0 width: 40 height: 20).
      s := DisplaySimulator checksumOf: f.
      (self expect: s = (DisplaySimulator checksumOf: b)) to beFalse.
      (self expect: s = (DisplaySimulator checksumOf: a)) to beFalse].
    (self expect: (DisplaySimulator checksumOf: (device motion: {#reveal. Rect x: 0 y: 0 width: 5 height: 1} frame: 6 of: 6 before: b after: a area: b bounds)))
      to equal: (DisplaySimulator checksumOf: a)
  ]
  testMotionPreferenceAndTerminal [
    | s d |
    s := UiSettings new.
    (self expect: s motion) to equal: #on.
    s motion: 'off'.
    (self expect: (UiSettings fromString: s asText) motion) to equal: #off.
    d := NativeCellDevice on: DisplaySession simulated settings: s.
    [d forceMotion: true. (self expect: d animates) to beFalse] ensure: [d close].
    "au terminal : rien n'est noté"
    d := Desktop on: (Screen width: 30 height: 8).
    d motion: {#reveal. Rect x: 0 y: 0 width: 3 height: 3}.
    d notify: 'note'.
    (self expect: true) to beTrue
  ]
  "échelle par moniteur (épique #522, étape 12) : la fenêtre passe sur un moniteur de densité double ;
   thème, peintre et caches refaits à chaud, image peinte identique à celle d'un écran ouvert à cette
   échelle (l'assistant simulé garde son image : la taille vient ici du test)"
  testScaleChangeIsFollowedHot [
    | w h cw hot fresh d dk win |
    win := desktop open: (TextView new text: 'bonjour'; yourself) title: 'Texte'.
    desktop refresh.
    w := device painter form width. h := device painter form height.
    cw := device painter cellWidth.
    device handle: {#size. w * 2. h * 2. 2}.
    (self expect: device theme deviceScale) to equal: 2.
    (self expect: device painter cellWidth) to equal: cw * 2.
    (self expect: device columns) to equal: 70.
    desktop refresh.
    hot := self pixelsOf: win on: device.
    d := NativeCellDevice on: DisplaySession simulated settings: UiSettings new.
    [d openTitle: 'essai' columns: 70 rows: 24.
     d handle: {#size. w * 2. h * 2. 2}.
     dk := Desktop on: (Screen width: 70 height: 24).
     dk device: d.
     win := dk open: (TextView new text: 'bonjour'; yourself) title: 'Texte'.
     dk refresh.
     fresh := self pixelsOf: win on: d] ensure: [d close].
    (self expect: hot) to equal: fresh
  ]
  "empreinte des pixels d'une fenêtre (l'heure de la barre du haut change d'un écran à l'autre)"
  pixelsOf: aWindow on: aDevice [ ^DisplaySimulator checksumOf: (aDevice painter form copyRect: (aDevice painter pixelsOf: aWindow bounds)) ]
  "échelle non fiable : ignorée"
  testBadScaleIsIgnored [
    | s |
    s := device theme deviceScale.
    device handle: #(#size 100 100 0).
    device handle: #(#size 100 100 99).
    device handle: #(#size 100 100 #deux).
    (self expect: device theme deviceScale) to equal: s
  ]
  "une fenêtre détachée sur un autre moniteur a sa propre échelle"
  testDetachedWindowHasItsMonitorScale [
    | w |
    w := desktop open: (TextView new text: 'bonjour'; yourself) title: 'Texte'.
    desktop refresh.
    desktop detach: w.
    desktop refresh.
    (self expect: (device painterOfWindow: w) theme deviceScale) to equal: 1.
    device handle: {#inWindow. 1. #(#size 800 600 2)}.
    (self expect: (device painterOfWindow: w) theme deviceScale) to equal: 2.
    (self expect: device theme deviceScale) to equal: 1.
    desktop refresh.
    (self expect: (device painterOfWindow: w) form width) to equal: w buffer width * device painter cellWidth * 2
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
  "barre des menus native : ni liste des fenêtres ni mode ; zone d'état à droite (domaine, jauge de
   mémoire, date)"
  testMenuBarStatus [
    | bar status |
    desktop open: (TextView new text: 'bonjour'; yourself) title: 'Essai'.
    desktop draw.
    (self expect: (desktop topBarSegments anySatisfy: [:s | (s at: 3) == #window])) to beFalse.
    bar := desktop screen decorations detect: [:d | d first == #menubar].
    status := (bar at: 4) at: 2.
    (self expect: status size) to equal: 3.
    (self expect: (status first first startsWith: 'vat hôte')) to beTrue.
    (self expect: (status at: 2) size) to equal: 3.
    (self expect: (((status at: 2) at: 2) between: 0 and: 1000)) to beTrue.
    (self expect: ((desktop screen lineAt: 0) includesSubstring: 'flottant')) to beFalse
  ]
  "une fenêtre : titre, deux côtés, barre de redimensionnement ; case plein écran seulement ici"
  testWindowFrame [
    | w ds t |
    w := desktop open: (TextView new text: 'bonjour'; yourself) title: 'Essai'.
    desktop draw.
    ds := desktop screen decorations select: [:d | #(#wtitle #wframe #wedge #shadow) includes: d first].
    (self expect: (ds collect: [:d | d first]) asArray) to equal: #(#wtitle #wedge #wedge #wedge #wframe #shadow #shadow).
    (self expect: (ds first at: 4)) to equal: #('Essai' true true).
    "l'onglet : aussi large que son titre ; fermeture à gauche, plein écran au bout"
    t := w tabColumns.
    (self expect: t) to equal: 20.
    (self expect: (ds first at: 2) width) to equal: t.
    (self expect: (w isCloseX: 1 y: 0)) to beTrue.
    (self expect: (w isZoomX: t - 2 y: 0)) to beTrue.
    (self expect: (w isTitleX: t - 2 y: 0)) to beFalse.
    (self expect: (w isTitleX: 6 y: 0)) to beTrue.
    "au-delà de l'onglet, la rangée du titre n'est plus la fenêtre : un clic va au bureau"
    (self expect: (w isTitleX: t + 1 y: 0)) to beFalse.
    (self expect: (w hitsX: w bounds x + t + 1 y: w bounds y)) to beFalse.
    (self expect: (w hitsX: w bounds x + t + 1 y: w bounds y + 1)) to beTrue.
    "le contenu va jusqu'au bord droit ; la colonne de gauche prend le fond de sa voisine"
    (self expect: w content bounds width) to equal: w bounds width - 1.
    self click: w bounds x + t - 2 y: w bounds y.
    (self expect: desktop isZoomed) to beTrue
  ]
  "vues qui défilent seules (texte, listes) : la barre de NeXT à l'écran natif, toujours pour le
   texte, quand elle déborde pour une liste ; flèches en bas, appui sur la barre : saut"
  testTextAndListScrollBars [
    | tv w x lv w2 ws |
    tv := TextView new.
    tv text: ((1 to: 100) inject: '' into: [:a :i | a , i printString , (String with: Character nl)]).
    w := desktop open: tv title: 'Texte'.
    desktop draw.
    (self expect: tv hasVBar) to beTrue.
    (self expect: tv textColumns) to equal: tv bounds width - 2.
    ws := desktop screen decorations select: [:d | d first == #scroll].
    (self expect: ws size) to equal: 1.
    (self expect: ((ws first at: 2) width)) to equal: 2.
    x := w content bounds x + w bounds x + tv bounds width - 1.
    self click: x y: w bounds y + 1 + tv bounds height - 1.
    (self expect: tv top) to equal: 1.
    self click: x y: w bounds y + 1 + tv bounds height - 2.
    (self expect: tv top) to equal: 0.
    self click: x y: w bounds y + 1 + (tv bounds height // 2).
    (self expect: tv top > 20) to beTrue.
    "une liste qui tient n'a pas de barre ; qui déborde, si"
    lv := ListView new.
    lv items: #('a' 'b').
    w2 := desktop open: lv title: 'Liste'.
    desktop draw.
    (self expect: lv hasVBar) to beFalse.
    lv items: (1 to: 200) asArray.
    desktop invalidate. desktop draw.
    (self expect: lv hasVBar) to beTrue
  ]
  "à l'écran natif, la barre de défilement a deux colonnes et ses flèches en bas"
  testNativeScrollBar [
    | v sv w deco x |
    v := Vertical new.
    1 to: 40 do: [:i | v add: (Label text: 'ligne ' , i printString) size: (Constraint fixed: 1)].
    sv := ScrollView on: v.
    w := desktop open: sv title: 'Défilement'.
    desktop draw.
    (self expect: sv barWidth) to equal: 2.
    deco := desktop screen decorations detect: [:d | d first == #scroll].
    (self expect: (deco at: 2) width) to equal: 2.
    x := w bounds x + 1 + sv barX.
    self click: x y: w bounds y + 1 + sv height - 1.
    (self expect: sv offsetY) to equal: 1.
    self click: x y: w bounds y + 1 + sv height - 2.
    (self expect: sv offsetY) to equal: 0
  ]
  "plein écran sans place pour l'image de l'écran (≈ 250 Mo, au-delà du tas) : le bureau ne s'arrête
   pas, il revient à sa grille, puis suit un changement de taille qui tient"
  testResizeWithoutRoomKeepsTheGrid [
    | p |
    p := device painter.
    desktop invalidate. desktop refresh.
    device resize: {#size. 9000. 7000. 1}.
    (self expect: device columns > 70) to beTrue.
    desktop checkResize. desktop refresh.
    (self expect: {device columns. device rows}) to equal: #(70 24).
    (self expect: {p columns. p rows}) to equal: #(70 24).
    desktop checkResize. desktop refresh.
    (self expect: desktop screen width) to equal: 70.
    (self expect: p form width) to equal: 70 * p cellWidth.
    device resize: {#size. 80 * p cellWidth. 30 * p cellHeight. 1}.
    desktop checkResize. desktop refresh.
    (self expect: {p columns. p rows}) to equal: #(80 30).
    (self expect: p form height) to equal: 30 * p cellHeight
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
  "défilement au pixel près : une part de cran décale dans l'assistant la vue de texte sous le
   pointeur (trois rangées par cran), son image et son empreinte restant celles de la VM ; sans
   molette, la vue revient à la grille ; hors d'une vue qui défile, rien"
  testWheelPartNudgesTheTextUnderThePointer [
    | s w tv px py n ch before |
    s := WriteStream on: String new.
    1 to: 60 do: [:i | s nextPutAll: 'ligne ' , i printString; nl].
    tv := TextView new text: s contents; yourself.
    w := desktop open: tv title: 'Texte'.
    desktop refresh.
    before := device session remoteChecksum.
    ch := device painter cellHeight.
    px := (tv absoluteX + 2) * device painter cellWidth. py := (tv absoluteY + 3) * ch.
    device handle: {#wheelRest. 0. 40. px. py}.
    n := device session lastNudge.
    (self expect: n notNil) to beTrue.
    (self expect: n last) to equal: ((0 - 40) * 3 * ch quo: 100).
    (self expect: n first) to equal: (device painter pixelsOf: ((Rect x: tv absoluteX y: tv absoluteY width: tv bounds width height: tv bounds height) intersect: w bounds)).
    (self expect: device session remoteChecksum) to equal: before.
    (Delay forMilliseconds: NativeCellDevice nudgeDelayMs + 50) wait.
    (self expect: device session lastNudge) to beNil.
    (self expect: device session wheelRest) to equal: #(0 0).
    device handle: {#wheelRest. 0. 40. 1. 1}.
    (self expect: device session lastNudge) to beNil
  ]
  "forme du pointeur : la vue sous le pointeur la donne (texte, bouton, bouton désactivé), le cadre
   de la fenêtre aussi (titre, coin, cases) ; envoyée à l'assistant seulement quand elle change"
  testPointerShapeFollowsTheViewUnderIt [
    | tv w bw b move at |
    desktop mode: #floating.
    tv := TextView new text: 'bonjour'; yourself.
    w := desktop open: tv title: 'Texte'.
    w floatBounds: (Rect x: 2 y: 2 width: 30 height: 10).
    b := Button label: 'Valider'.
    bw := desktop open: b title: 'Bouton'.
    bw floatBounds: (Rect x: 36 y: 2 width: 20 height: 6).
    desktop relayout. desktop refresh.
    move := [:x :y | desktop handleMouse: (MouseEvent from: (MouseEvent encode: 3 action: 2 x: x y: y mods: 0)). device session lastCursor].
    at := [:v | {v absoluteX + 1. v absoluteY}].
    (self expect: (move value: (at value: tv) first value: (at value: tv) last)) to equal: #text.
    (self expect: (move value: (at value: b) first value: (at value: b) last)) to equal: #hand.
    b disabled: true.
    (self expect: (move value: (at value: b) first value: (at value: b) last)) to equal: #forbidden.
    (self expect: (move value: w bounds x + 8 value: w bounds y)) to equal: #move.
    (self expect: (move value: w bounds right - 1 value: w bounds bottom - 1)) to equal: #resize.
    (self expect: (move value: 60 value: 18)) to equal: #arrow.
    (self expect: (move value: 5 value: 0)) to equal: #arrow
  ]
  "fichiers déposés depuis le système : à l'application de la fenêtre dessous (ici le shell, qui
   insère les chemins cités) ; un chemin absent ou relatif est laissé"
  testDroppedFilesGoToTheApplicationUnderThem [
    | t w r |
    (Fs isDirectory: '/depot') ifFalse: [Fs mkdir: '/depot'].
    Fs write: '/depot/a b.txt' with: 'x'. Fs write: '/depot/l''x' with: 'y'.
    t := ShellTool openIn: desktop.
    desktop refresh.
    w := t window.
    r := device painter pixelsOf: (Rect x: w bounds x + 2 y: w bounds y + 2 width: 1 height: 1).
    device handle: {#files. r left. r top. #('/depot/a b.txt' '/absent' 'relatif' '/depot/l''x')}.
    (self expect: t input text) to equal: '''/depot/a b.txt'' ''/depot/l''\''''x'' '.
    device handle: {#files. r left. r top. #('/absent')}.
    (self expect: t input text) to equal: '''/depot/a b.txt'' ''/depot/l''\''''x'' '
  ]
  "page web : un fichier déposé arrive par morceaux, écrit dans ~/Dépôts sous un nom sûr, puis
   déposé ; un morceau qui ne suit pas abandonne l'arrivée"
  testDroppedFileContentIsWrittenThenDropped [
    | t w r p |
    t := ShellTool openIn: desktop.
    desktop refresh.
    w := t window.
    r := device painter pixelsOf: (Rect x: w bounds x + 2 y: w bounds y + 2 width: 1 height: 1).
    p := Fs join: (Fs absolute: '~/Dépôts') with: '_x.txt'.
    (Fs exists: p) ifTrue: [Fs unlink: p].
    device handle: {#fileData. r left. r top. '../x.txt'. 0. #[104 105]. false}.
    device handle: {#fileData. r left. r top. '../x.txt'. 2. #[10]. true}.
    (self expect: (Fs read: p)) to equal: 'hi
'.
    (self expect: t input text) to equal: '''' , p , ''' '.
    device handle: {#fileData. r left. r top. 'y.txt'. 0. #[1]. false}.
    device handle: {#fileData. r left. r top. 'y.txt'. 5. #[1]. true}.
    (self expect: t input text) to equal: '''' , p , ''' '
  ]
  "fenêtre détachée (version 7) : montrée dans une fenêtre du système à elle (son tampon), plus
   composée sur l'écran ni touchée à sa place ; ses touches et clics lui reviennent ; la refermer
   la rattache au bureau"
  testDetachedWindowLivesInASystemWindow [
    | tv w b id before r |
    tv := TextView new text: 'bonjour'; yourself.
    w := desktop open: tv title: 'Texte'.
    desktop refresh.
    (self expect: (desktop canDetach: w)) to beTrue.
    b := w bounds.
    desktop detach: w.
    desktop refresh.
    (self expect: (desktop isDetached: w)) to beTrue.
    (self expect: device systemWindowIds) to equal: #(1).
    id := 1.
    (self expect: (desktop windowAtX: b x + 2 y: b y + 2) == w) to beFalse.
    (self expect: ((desktop screen cells at: (b y + 2) * desktop screen width + b x + 3) bitAnd: 16777215) = ($o value)) to beFalse.
    device session target: id.
    (self expect: device session remoteChecksum) to equal: (DisplaySimulator checksumOf: (device painterOfWindow: w) form).
    device session target: 0.
    before := tv text.
    device handle: {#inWindow. id. $x value}.
    (self expect: tv text = before) to beFalse.
    r := device painterOfWindow: w.
    device handle: {#inWindow. id. MouseEvent encode: 0 action: 0 x: 3 * r cellWidth y: 2 * r cellHeight mods: 0}.
    (self expect: desktop active) to beIdenticalTo: w.
    device handle: {#inWindow. id. #(#close)}.
    (self expect: (desktop isDetached: w)) to beFalse.
    desktop refresh.
    (self expect: device systemWindowIds) to equal: #().
    (self expect: (desktop windowAtX: b x + 2 y: b y + 2)) to beIdenticalTo: w
  ]
  "arbre d'accessibilité (version 8) : tiré des vues (fenêtre, bouton, case cochée), envoyé par
   différences ; focus au clavier ; une fenêtre fermée retire ses nœuds"
  testAccessibilityTreeFollowsTheViews [
    | box ok cb w r nodes byRole |
    ok := Button label: 'Valider'.
    cb := Checkbox label: 'Garder' value: true.
    box := Container new.
    box add: ok; add: cb.
    w := desktop open: box title: 'Dialogue'.
    desktop refresh.
    device updateAccessibility.
    r := device session remoteAccessibility.
    nodes := r last.
    byRole := Dictionary new.
    nodes do: [:n | byRole at: (n at: 3) put: n].
    (self expect: (byRole at: #window) ) to equal: (byRole at: #window).
    (self expect: ((byRole at: #window) at: 4)) to equal: 'Dialogue'.
    (self expect: ((byRole at: #button) at: 4)) to equal: 'Valider'.
    (self expect: ((byRole at: #button) at: 2)) to equal: (byRole at: #window) first.
    (self expect: (((byRole at: #checkbox) at: 6) bitAnd: 4)) to equal: 4.
    (self expect: r first) to equal: (byRole at: #button) first.
    cb value: false.
    desktop refresh.
    device updateAccessibility.
    r := device session remoteAccessibility.
    (self expect: (((r last detect: [:n | (n at: 3) == #checkbox]) at: 6) bitAnd: 4)) to equal: 0.
    desktop close: w.
    desktop refresh.
    device updateAccessibility.
    (self expect: device session remoteAccessibility last) to equal: #()
  ]
  "saisie composée : le texte en composition se montre souligné au curseur de texte, sans toucher
   aux cellules du bureau ; fini, l'image revient à celle d'avant ; la place du curseur part vers
   l'assistant (fenêtre de l'IME)"
  testPreeditIsShownAtTheCaret [
    | tv w before cx cy cell r |
    tv := TextView new text: 'bonjour'; yourself.
    w := desktop open: tv title: 'Texte'.
    desktop refresh. desktop refresh.
    before := DisplaySimulator checksumOf: device painter form.
    cx := desktop screen cursorX. cy := desktop screen cursorY.
    cell := desktop screen cells at: cy * desktop screen width + cx + 1.
    (self expect: desktop screen isCursorShown) to beTrue.
    r := device painter pixelsOf: (Rect x: cx y: cy width: 1 height: 1).
    (self expect: device session lastCaret) to equal: {r left. r top. r width. r height}.
    device handle: #(#preedit 'é' 1).
    (self expect: device preedit) to equal: 'é'.
    desktop refresh.
    (self expect: (DisplaySimulator checksumOf: device painter form) = before) to beFalse.
    (self expect: (desktop screen cells at: cy * desktop screen width + cx + 1)) to equal: cell.
    device handle: #(#preedit '' 0).
    desktop refresh.
    (self expect: (DisplaySimulator checksumOf: device painter form)) to equal: before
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
  "la partie transparente d'une fenêtre soulevée (rangée du titre hors de l'onglet) n'est pas dans ce
   qui est reposé au lâcher : ses cellules sont repeintes depuis l'écran, ce qui est dessous à la
   nouvelle place. Des pixels qui ne suivent pas les cellules (barbouillés ici à l'ancienne place,
   comme ce qui était sous la fenêtre à l'appui) ne la suivent pas ; l'assistant reçoit la zone
   (liftHole, version 10)"
  testDroppedWindowRepaintsItsSeeThroughPart [
    | w cw ch px py hole after scribbled |
    desktop mode: #floating.
    w := desktop open: (TextView new text: (self texte: 30); yourself) title: 'Vue'.
    w floatBounds: (Rect x: 10 y: 5 width: 34 height: 10).
    desktop relayout. desktop refresh.
    hole := desktop seeThroughOf: w.
    (self expect: hole) to equal: (Rect x: 10 + w tabColumns y: 5 width: 34 - w tabColumns height: 1).
    device painter form fill: (device painter pixelsOf: hole) color: 16rFF00FF.
    scribbled := (device painter form copyRect: (device painter pixelsOf: hole)) bits.
    cw := device painter cellWidth. ch := device painter cellHeight.
    px := (w bounds x + 4) * cw + 2. py := w bounds y * ch + 3.
    self pixelMouse: 0 x: px y: py.
    desktop refresh.
    self pixelMouse: 2 x: px + (3 * cw) y: py + (4 * ch).
    self pixelMouse: 1 x: px + (3 * cw) y: py + (4 * ch).
    desktop refresh.
    (self expect: {w bounds x. w bounds y}) to equal: #(13 9).
    after := (device painter form copyRect: (device painter pixelsOf: (desktop seeThroughOf: w))) bits.
    (self expect: after = scribbled) to beFalse.
    desktop screen invalidate. desktop invalidate. desktop refresh.
    (self expect: after) to equal: (device painter form copyRect: (device painter pixelsOf: (desktop seeThroughOf: w))) bits
  ]
  "une fenêtre dont le tampon n'est pas encore à sa taille (application qui ne l'a pas dessiné : un
   Navigateur qui s'ouvre) est en blanc, sauf la rangée du titre hors de l'onglet, qui montre ce qui
   est dessous (remplie, elle restait blanche)"
  testWindowWithoutBufferKeepsItsSeeThroughPart [
    | w s b |
    desktop mode: #floating.
    w := desktop open: (TextView new text: (self texte: 5); yourself) title: 'Vue'.
    w floatBounds: (Rect x: 10 y: 5 width: 34 height: 10).
    desktop relayout. desktop refresh.
    s := desktop screen.
    w bounds: (Rect x: 10 y: 5 width: 36 height: 10).
    (self expect: w hasBufferOfSize) to beFalse.
    b := w bounds.
    s atX: b x + w tabColumns + 2 y: b y put: 90 attr: 0.
    "l'ancien tampon (34 colonnes) est recopié par-dessus : la colonne 34 n'est que remplie"
    s atX: b x + 34 y: b y + 3 put: 90 attr: 0.
    w compositeOn: s clip: s bounds.
    (self expect: (s charAtX: b x + w tabColumns + 2 y: b y)) to equal: 90.
    (self expect: (s charAtX: b x + 34 y: b y + 3)) to equal: 32
  ]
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
  "les k premiers pas de testWindowMoveByBitBltEqualsFullRepaint, puis la comparaison avec un
   repeint complet, sans glisser l'autre fenêtre (qui repeignait ce que le décalage avait laissé faux)"
  movesThenFullRepaint: k [
    | dessous dessus moves x y |
    desktop mode: #floating.
    dessous := desktop open: (TextView new text: (self texte: 30); yourself) title: 'Dessous'.
    dessous floatBounds: (Rect x: 4 y: 3 width: 30 height: 12).
    dessus := desktop open: (TextView new text: (self texte: 30); yourself) title: 'Dessus'.
    dessus floatBounds: (Rect x: 20 y: 6 width: 28 height: 10).
    desktop relayout. desktop refresh.
    moves := #(#(1 0) #(1 1) #(0 1) #(-2 0) #(3 -1) #(-1 -1) #(0 -2) #(5 0)) copyFrom: 1 to: k.
    x := dessus bounds x + 3. y := dessus bounds y.
    self mouse: 0 x: x y: y. desktop refresh.
    moves do: [:d | x := x + d first. y := y + d last. self mouse: 2 x: x y: y. desktop refresh].
    self mouse: 1 x: x y: y. desktop refresh.
    (self expect: (DisplaySimulator checksumOf: device painter form)) to equal: self fullRepaintChecksum
  ]
  "pas en diagonale : la colonne découverte (blanc sous l'ancien cadre, même fond que le blanc de la
   fenêtre de dessous) garde le filet de l'ancien bord si le décalage ne l'invalide pas"
  testWindowMoveDiagonalEqualsFullRepaint [ self movesThenFullRepaint: 2 ]
  "tous les pas : l'ombre décalée avec la fenêtre, passée du bureau au cadre de l'autre fenêtre, se
   recompose sur son nouveau fond"
  testWindowMovesEqualFullRepaint [ self movesThenFullRepaint: 8 ]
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
    "la corbeille en bas de la première colonne, les autres sur la grille dans leur ordre"
    (desktop deskIcons reject: [:k | k target isNil]) doWithIndex: [:k :n | (self expect: {k column. k row}) to equal: (slots at: n)].
    (self expect: ((desktop deskIcons detect: [:k | k target isNil]) row)) to equal: desktop area bottom - DeskIcon height - 1.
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
  "Dock de NeXT : colonne de tuiles à droite (logo, applications rangées, fenêtres réduites en bas) ;
   une fenêtre réduite n'est ni dessinée ni active, sa tuile la rend"
  testDock [
    | a b tiles x |
    a := desktop open: TextView new title: 'Un'.
    b := desktop open: TextView new title: 'Deux'.
    (self expect: desktop area right) to equal: 70 - desktop dockColumns.
    tiles := desktop dockTiles.
    (self expect: (tiles first at: 6)) to equal: #launcher.
    (self expect: (tiles at: 2) last) to equal: 'Workspace'.
    (self expect: ((tiles at: 2) at: 3)) to equal: #idle.
    desktop minimize: b.
    (self expect: b isMinimized) to beTrue.
    (self expect: desktop active) to beIdenticalTo: a.
    (self expect: (desktop windowAtX: b bounds x + 2 y: b bounds y + 2) == b) to beFalse.
    tiles := desktop dockTiles.
    (self expect: tiles last last) to beIdenticalTo: b.
    (self expect: (tiles last at: 3)) to equal: #mini.
    (self expect: (tiles last at: 4)) to equal: 'Deux'.
    (self expect: tiles last first + desktop dockTileRows) to equal: 24.
    desktop draw.
    (self expect: ((desktop screen decorations select: [:d | d first == #dock]) collect: [:d | (d at: 4) at: 2]) asArray) to equal: (tiles collect: [:t | t at: 3]) asArray.
    x := 70 - 3.
    self click: x y: tiles last first + 1.
    (self expect: b isMinimized) to beFalse.
    (self expect: desktop active) to beIdenticalTo: b
  ]
  "Transcript à l'écran natif : l'heure devant chaque ligne (dans la vue seulement), le niveau en rouge"
  testTranscriptStamps [
    | v ds |
    desktop transcript nextPutAll: 'un'; nl; nextPutAll: 'Avertissement : deux'; nl.
    TranscriptTool openIn: desktop.
    desktop draw.
    v := (desktop windows detect: [:w | w title = 'Transcript']) content.
    (self expect: desktop transcript contents) to equal: 'un
Avertissement : deux
'.
    (self expect: (v isStampAt: (v text splitLines at: 1))) to beTrue.
    (self expect: ((v text splitLines at: 2) copyFrom: 10 to: 22)) to equal: 'Avertissement'.
    (self expect: (v stampedText: '')) to equal: ''.
    (self expect: (v stampedText: 'a

b') splitLines size) to equal: 3
  ]
  "menus de NeXT à l'écran natif : rangées de 20 px hors de la grille de 17 ; le clic trouve
   l'entrée au pixel près (décalage du pointeur dans sa cellule)"
  testNextMenuPitch [
    | m sub d |
    sub := 0.
    m := PopupMenu entries: {'A' -> [nil]. 'B' -> [nil]. 'C' -> {'C1' -> [nil]}}.
    m compact: true.
    m style: #vertical title: 'T'.
    m pitch: {17. 20. [sub]}.
    m fitAtX: 0 y: 0 in: (Rect x: 0 y: 0 width: 70 height: 24).
    "titre et trois rangées de 20 px, ombre de 2 : 82 px, 5 cellules"
    (self expect: m bounds height) to equal: 5.
    sub := 10. (self expect: (m levelAtX: 1 y: 0)) to beNil.
    sub := 5. (self expect: (m levelAtX: 1 y: 1) last) to equal: 1.
    sub := 10. (self expect: (m levelAtX: 1 y: 2) last) to equal: 2.
    sub := 0. (self expect: (m levelAtX: 1 y: 3) last) to equal: 2.
    sub := 16. (self expect: (m levelAtX: 1 y: 3) last) to equal: 3.
    "le sous-menu : son titre à la cellule la plus proche de l'entrée choisie (60 px : cellule 4)"
    m select: 3.
    m enter: (m entries at: 3) value.
    (self expect: ((m levels at: 2) at: 4)) to equal: 4.
    d := Screen width: 70 height: 24. d collectDecorations.
    m bounds: (Rect x: 0 y: 0 width: m preferredWidth height: m preferredHeight).
    m drawOn: (Canvas on: d).
    (self expect: ((d decorations select: [:e | e first == #menu]) collect: [:e | (e at: 4) last]) asArray) to equal: #(20 20).
    (self expect: (d decorations allSatisfy: [:e | e first ~~ #menu or: [PixelLook isValid: #menu data: (e at: 4)]])) to beTrue
  ]
  "menu de NeXT : Infos (description de l'application, Préférences), Cacher (fenêtres en tuiles)"
  testNextInfoAndHide [
    | ws app es |
    ws := Workspace openIn: desktop.
    app := desktop applications detect: [:a | a class == Workspace].
    es := desktop infoEntriesFor: app.
    (self expect: es first value) to equal: #disabled.
    (self expect: es last key) to equal: 'Préférences…'.
    desktop hideApplication: app.
    (self expect: ((desktop windows select: [:w | w application == app]) allSatisfy: [:w | w isMinimized])) to beTrue.
    (self expect: desktop active) to beNil
  ]
  "la case de réduction de l'onglet"
  testMinimizeBox [
    | w t |
    w := desktop open: TextView new title: 'Essai'.
    desktop draw.
    t := w tabColumns.
    (self expect: (w isMiniX: t - 4 y: 0)) to beTrue.
    (self expect: (w isZoomX: t - 4 y: 0)) to beFalse.
    self click: w bounds x + t - 4 y: w bounds y.
    (self expect: w isMinimized) to beTrue.
    (self expect: desktop active) to beNil
  ]
  "menus verticaux : plus de menus dans la barre ; Détacher à la fin de chaque menu"
  testVerticalMenusAndTearOff [
    | w es |
    device useSettings: (UiSettings new menus: #vertical; yourself).
    (self expect: desktop menuStyle) to equal: #vertical.
    (self expect: (desktop topBarSegments anySatisfy: [:s | (s at: 3) == #menu])) to beFalse.
    es := desktop tearOffEntries: {'Copier' -> [nil]} named: 'Edit' for: nil.
    (self expect: es size) to equal: 3.
    (self expect: (es at: 2) value) to equal: #separator.
    (self expect: es last key) to equal: (I18n ui: '» Détacher')
  ]
  "menus de NeXT (thème nuit) : un menu surgissant (clic droit) prend leur allure, titre de
   l'application active ; menus du GEM : sans titre"
  testPopupMenuFollowsTheNextMenus [
    | deco |
    device useSettings: (UiSettings theme: #nuit).
    desktop open: (TextView new text: (self texte: 5); yourself) title: 'Vue'.
    desktop draw.
    desktop syncUI: [desktop openMenu: {'Un' -> [nil]. '' -> #separator. 'Deux' -> [nil]} atX: 10 y: 5].
    desktop draw.
    (self expect: desktop overlay style) to equal: #vertical.
    (self expect: desktop overlay entries size) to equal: 2.
    deco := desktop screen decorations detect: [:d | d first == #menu].
    (self expect: ((deco at: 4) at: 4)) to equal: #vertical.
    (self expect: ((deco at: 4) at: 5)) to equal: desktop popupMenuTitle.
    desktop overlay close: nil.
    device useSettings: (UiSettings theme: #platine).
    desktop syncUI: [desktop openMenu: {'Un' -> [nil]} atX: 10 y: 5].
    (self expect: desktop overlay style) to equal: #bar
  ]
  "un menu ouvert sur du texte : les cellules qu'il cache ne se peignent pas (son image les couvre),
   l'image reste celle d'un repeint complet, à l'ouverture, en changeant d'entrée et à la fermeture"
  testMenuOverTextPaintsLikeAFullRepaint [
    | w m |
    desktop mode: #floating.
    w := desktop open: (TextView new text: (self texte: 30); yourself) title: 'Dessous'.
    w floatBounds: (Rect x: 4 y: 2 width: 50 height: 18).
    desktop relayout. desktop refresh.
    {UiSettings theme: #platine. UiSettings theme: #nuit} do: [:s |
      device useSettings: s.
      desktop refresh.
      desktop syncUI: [desktop openMenu: {'Ouvrir' -> [nil]. 'Fermer la vue' -> [nil]. 'Plus' -> {'a' -> [nil]}} atX: 10 y: 5].
      desktop refresh.
      m := desktop overlay.
      (self expect: (DisplaySimulator checksumOf: device painter form)) to equal: self fullRepaintChecksum.
      m select: 2. desktop invalidate. desktop refresh.
      (self expect: (DisplaySimulator checksumOf: device painter form)) to equal: self fullRepaintChecksum.
      m close: nil. desktop refresh.
      (self expect: (DisplaySimulator checksumOf: device painter form)) to equal: self fullRepaintChecksum]
  ]
  "menus des maquettes : traits sautés, raccourcis du GEM, largeur compacte, données du dessin"
  testMenuSeparatorsAndShortcuts [
    | n m deco |
    n := 0.
    m := PopupMenu entries: {'' -> #separator. 'Faire (Ctrl-D)' -> [n := n + 1]. '' -> #separator. 'Variables (types)' -> [nil]. 'Off' -> #disabled}.
    (self expect: m selection) to equal: 2.
    m select: 3.
    (self expect: m selection) to equal: 4.
    m select: 1.
    (self expect: m selection) to equal: 2.
    m close: (m entries at: 1).
    (self expect: n) to equal: 0.
    (self expect: (PopupMenu shortcutOf: 'Faire (Ctrl-D)')) to equal: 'Ctrl-D'.
    (self expect: (PopupMenu shortcutOf: 'Variables (types)')) to beNil.
    (self expect: (PopupMenu shortcutOf: 'Paver (F2)')) to equal: 'F2'.
    (self expect: (PopupMenu gemShortcutOf: 'Ctrl-D')) to equal: '^D'.
    (self expect: (PopupMenu gemShortcutOf: 'Maj-Ctrl-D')) to equal: '⇧^D'.
    (self expect: (PopupMenu gemShortcutOf: 'Alt-T')) to equal: '◆T'.
    (self expect: (PopupMenu gemShortcutOf: 'F2')) to equal: 'F2'.
    (self expect: (PopupMenu nextLetterOf: 'Ctrl-D')) to equal: 'd'.
    (self expect: (PopupMenu nextLetterOf: 'Maj-Ctrl-D')) to equal: 'D'.
    m compact: true.
    (self expect: m preferredWidth) to equal: 27.
    (self expect: m preferredHeight) to equal: 5.
    desktop draw.
    desktop syncUI: [desktop openMenu: m entries atX: 2 y: 1].
    desktop draw.
    deco := desktop screen decorations detect: [:d | d first == #menu].
    (self expect: ((deco at: 4) first collect: [:r | r at: 2]) asArray) to equal: #(#sep #item #sep #item #disabled).
    (self expect: (deco at: 4) size) to equal: 5.
    (self expect: ((deco at: 4) at: 4)) to equal: #bar.
    (self expect: (PixelLook isValid: #menu data: (deco at: 4))) to beTrue
  ]
  "menus de NeXT : titre, sous-menu ouvert à droite de son parent qui reste montré, lettre du
   raccourci, retour au parent par un clic"
  testCascadeMenu [
    | n m ls |
    n := 0.
    m := PopupMenu entries: {'Fichier' -> {'Ouvrir (Ctrl-O)' -> [n := n + 1]}. '' -> #separator. 'Évaluer' -> {'Faire (Ctrl-D)' -> [n := n + 10]. '' -> #separator. 'Afficher' -> [nil]}}.
    m compact: true.
    m style: #vertical title: 'Workspace'.
    "pas de traits entre les groupes dans les menus de NeXT (ni au premier niveau ni en cascade)"
    (self expect: m entries size) to equal: 2.
    m fitAtX: 0 y: 1 in: (Rect x: 0 y: 0 width: 70 height: 24).
    (self expect: m levels size) to equal: 1.
    m select: 2.
    m enter: (m entries at: 2) value.
    ls := m levels.
    (self expect: ls size) to equal: 2.
    (self expect: ((ls at: 2) at: 2)) to equal: 'Évaluer'.
    (self expect: (m entries collect: [:e | e key])) to equal: #('Faire (Ctrl-D)' 'Afficher').
    "le sous-menu à droite du parent, son titre à la hauteur de son entrée (rangée 2 : titre, Fichier, Évaluer)"
    (self expect: ((ls at: 2) at: 3)) to equal: (m widthOf: ls first first title: 'Workspace') + 1.
    (self expect: ((ls at: 2) at: 4)) to equal: 2.
    (self expect: m bounds width) to equal: ((ls at: 2) at: 3) + (m widthOf: (ls at: 2) first title: 'Évaluer').
    m handleKey: $d value.
    (self expect: n) to equal: 10.
    m enter: {'X' -> [nil]}.
    (self expect: m levels size) to equal: 3.
    "un clic dans le premier niveau (Fichier) y revient : les sous-menus se ferment"
    m handleMouse: (MouseEvent from: (MouseEvent encode: 0 action: 0 x: 1 y: 1 mods: 0)).
    (self expect: m levels size) to equal: 1.
    (self expect: m selection) to equal: 1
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
  "Préférences : choisir le thème Nuit change la variante et les menus, et les choix montrés suivent"
  testPreferencesTheme [
    | app |
    app := PreferencesTool launchIn: desktop.
    (self expect: ((app choices at: 'theme') selected)) to equal: 1.
    (app choices at: 'theme') select: 2.
    (self expect: device settings variant) to equal: #nuit.
    (self expect: device settings menus) to equal: #vertical.
    (self expect: ((app choices at: 'variant') selected)) to equal: 2.
    (self expect: ((app choices at: 'menus') selected)) to equal: 3.
    (app choices at: 'theme') select: 1.
    (self expect: device settings) to equal: UiSettings new
  ]
  "navigateur à l'écran natif (maquettes) : colonne des protocoles, onglets, nombre de méthodes,
   chemin catégorie ▸ classe ▸ sélecteur"
  testNativeBrowser [
    | b tabs |
    b := Browser openIn: desktop.
    (self expect: b isNativeLayout) to beTrue.
    desktop syncUI: [desktop toggleZoom].
    (self expect: (b protocolIn: 'add: x [ <category: #adding> ^x ]')) to equal: 'adding'.
    (self expect: (b protocolIn: 'a [ <category: ''accessing''> ^1 ]')) to equal: 'accessing'.
    (self expect: (b protocolIn: 'a [ ^1 ]')) to beNil.
    desktop syncUI: [b selectClass: OrderedCollection. b selList selectItem: #addAll:].
    (self expect: (b addressLabel endsWith: 'OrderedCollection ▸ addAll:')) to beTrue.
    (self expect: b countLabel) to equal: b selList items size printString , ' méthodes'.
    (self expect: b protoList items first) to equal: '-- tous --'.
    (self expect: b activeTab) to equal: #instance.
    desktop syncUI: [b tabClicked: #classe].
    (self expect: b activeTab) to equal: #classe.
    desktop syncUI: [b tabClicked: #comment].
    (self expect: b activeTab) to equal: #comment.
    (self expect: (b source text startsWith: '"')) to beTrue.
    desktop draw.
    tabs := desktop screen decorations select: [:d | d first == #tab].
    (self expect: tabs isEmpty) to beFalse.
    (self expect: ((tabs select: [:d | (d at: 4) at: 2]) collect: [:d | (d at: 4) first]) asArray) to equal: #('Commentaire').
    (self expect: (PixelLook isValid: #tab data: (tabs first at: 4))) to beTrue
  ]
  "texte choisi d'un éditeur au natif : fond #textSel (jaune des maquettes) ; rien au terminal"
  testTextSelectionMark [
    | t |
    t := device theme.
    (self expect: ((t cellColors: Attr inverse + Attr mark) at: 2)) to equal: (t color: #textSel).
    (self expect: ((t cellColors: Attr inverse) at: 2)) to equal: (t color: #selOff).
    (self expect: (Attr sgr: Attr mark)) to equal: (Attr sgr: Attr plain).
    (self expect: ((Canvas on: (Screen width: 4 height: 1)) mark: 0)) to equal: 0
  ]
  "trait ondulé : sous le #sélecteur nommé par le message, sinon sous le texte de la ligne"
  testSquiggle [
    | v deco |
    v := TextView new.
    (self expect: (v squiggleColumnsIn: 'items fooo' message: 'Undefined ne comprend pas #fooo')) to equal: #(6 10).
    (self expect: (v squiggleColumnsIn: '  x := 1 ' message: 'type')) to equal: #(2 8).
    (self expect: (v squiggleColumnsIn: '   ' message: 'type')) to beNil.
    v text: 'a := 1.
items fooo'.
    desktop open: v title: 'Code'.
    v showProblems: {TypeProblem line: 2 message: 'ne comprend pas #fooo'}.
    desktop draw.
    deco := desktop screen decorations detect: [:d | d first == #squiggle] ifNone: [nil].
    (self expect: deco notNil) to beTrue.
    (self expect: (deco at: 2) width) to equal: 4.
    (self expect: (Screen isOverlay: #squiggle)) to beTrue.
    (self expect: (PixelLook isValid: #squiggle data: #())) to beTrue
  ]
  "Workspace natif (maquettes) : ligne d'information, sans volet des variables ni sortie tant qu'elle est vide"
  testNativeWorkspace [
    | w |
    w := Workspace openIn: desktop text: 'x := 3 + 4'.
    (self expect: w showsVariablesPane) to beFalse.
    (self expect: w showsInfoLine) to beTrue.
    (self expect: (w infoText startsWith: 'ligne 1, col ')) to beTrue.
    (self expect: w draftText) to equal: 'enregistré'.
    w sync: [w editor insert: ' '].
    (self expect: w draftText) to equal: 'non enregistré'.
    (self expect: (w window content children first == w editor)) to beTrue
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
      {#dock. Rect x: 0 y: 0 width: 9 height: 4. #(#logo #logo '' '')}.
      {#dock. Rect x: 0 y: 0 width: 9 height: 4. #(#shell #front '' '!')}.
      {#dock. Rect x: 0 y: 0 width: 9 height: 4. #(#objects #idle '' '')}.
      {#dock. Rect x: 0 y: 0 width: 9 height: 4. #(#workspace #mini 'notes.txt' '')}.
      {#tab. Rect x: 0 y: 0 width: 12 height: 1. #('Instance' true)}.
      {#tab. Rect x: 0 y: 0 width: 12 height: 1. #('Classe' false)}.
      {#squiggle. Rect x: 0 y: 0 width: 8 height: 1. #()}.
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
    (self expect: h) to equal: 13813945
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
