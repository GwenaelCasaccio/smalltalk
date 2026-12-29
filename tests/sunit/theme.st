"IHM native, étape 6 : réglages, thème Monolithe, peintre des cellules et bureau dans une fenêtre
 native (st/kernel/91-theme.st, 93-desktopnative.st ; assistant d'affichage simulé)"
TestCase subclass: UiSettingsTest [
  testDefaults [
    | s |
    s := UiSettings new.
    (self expect: s variant) to equal: #platine.
    (self expect: s desk) to equal: #gris.
    (self expect: s scrollSide) to equal: #right.
    (self expect: s menus) to equal: #both.
    (self expect: s scale) to equal: 1.
    (self expect: s codeSize) to equal: 12
  ]
  testRoundTripThroughText [
    | s t |
    s := UiSettings new variant: #nuit; desk: #ardoise; scrollSide: #left; menus: #vertical; scale: 3 / 2; codeSize: 14; yourself.
    t := UiSettings fromString: s asText.
    (self expect: t) to equal: s.
    (self expect: t scale) to equal: 3 / 2.
    (self expect: t codeSize) to equal: 14
  ]
  "texte non fiable : lignes inconnues, valeurs invalides, commentaires ignorés"
  testBadLinesAreIgnored [
    | s |
    s := UiSettings fromString: '# commentaire
variant nuit
desk violet
scale 1.3
codeSize 99
codeSize -4
menus bar extra
zorglub 3
scrollSide left'.
    (self expect: s variant) to equal: #nuit.
    (self expect: s desk) to equal: #gris.
    (self expect: s scale) to equal: 1.
    (self expect: s codeSize) to equal: 12.
    (self expect: s menus) to equal: #both.
    (self expect: s scrollSide) to equal: #left
  ]
  "thèmes nommés : Platine = les défauts ; Nuit = variante Nuit et menus de NeXT"
  testThemePresets [
    | s |
    (self expect: UiSettings new theme) to equal: #platine.
    (self expect: (UiSettings theme: #platine)) to equal: UiSettings new.
    s := UiSettings theme: #nuit.
    (self expect: s variant) to equal: #nuit.
    (self expect: s menus) to equal: #vertical.
    (self expect: s desk) to equal: #gris.
    (self expect: s theme) to equal: #nuit.
    "un réglage changé à la main : plus de thème nommé ; les autres réglages restent"
    s scale: 2; desk: #vert.
    (self expect: s theme) to beNil.
    s theme: 'platine'.
    (self expect: s theme) to equal: #platine.
    (self expect: s scale) to equal: 2.
    (self expect: [s theme: #rose]) to raise: UiSettingsError
  ]
  testSettersRefuseBadValues [
    (self expect: [UiSettings new variant: #rose]) to raise: UiSettingsError.
    (self expect: [UiSettings new scale: 13 / 10]) to raise: UiSettingsError.
    (self expect: [UiSettings new codeSize: 7]) to raise: UiSettingsError.
    (self expect: [UiSettings new codeSize: 49]) to raise: UiSettingsError.
    (self expect: [UiSettings new set: 'zorglub' to: '1']) to raise: UiSettingsError
  ]
  "au plus 256 lignes lues : un fichier démesuré ne coûte pas plus"
  testHugeInputIsBounded [
    | w s |
    w := WriteStream on: String new.
    300 timesRepeat: [w nextPutAll: 'desk vert'; nl].
    w nextPutAll: 'variant nuit'; nl.
    s := UiSettings fromString: w contents.
    (self expect: s desk) to equal: #vert.
    (self expect: s variant) to equal: #platine
  ]
  testSaveAndLoad [
    | previous s |
    (Fs exists: '/home') ifFalse: [Fs mkdir: '/home'].
    previous := Platform current readPreference: 'ui-settings'.
    [s := UiSettings new variant: #gem; codeSize: 16; yourself.
     (self expect: s save) to beTrue.
     (self expect: UiSettings load) to equal: s]
      ensure: [
        previous isNil
          ifTrue: [(Platform current preferencePath: 'ui-settings') ifNotNil: [:p | (Fs exists: p) ifTrue: [Fs unlink: p]]]
          ifFalse: [Platform current writePreference: 'ui-settings' with: previous]]
  ]
]

TestCase subclass: MonolitheThemeTest [
  theme: aString [ ^MonolitheTheme settings: (UiSettings fromString: aString) ]
  testVariantsHaveTheirTokens [
    (self expect: ((self theme: '') color: #paper)) to equal: 16rFFFFFF.
    (self expect: ((self theme: '') color: #focus)) to equal: 16rFFCB00.
    (self expect: ((self theme: 'variant nuit') color: #paper)) to equal: 16r1C1C1C.
    (self expect: ((self theme: 'variant nuit') color: #focus)) to equal: 16rFFCB00.
    (self expect: ((self theme: 'variant gem') color: #deskB)) to equal: 0
  ]
  "la variante GEM n'a que du noir et du blanc"
  testMonoIsBlackAndWhite [
    | t |
    t := self theme: 'variant gem'.
    (self expect: (t tokenNames allSatisfy: [:k | | c | c := t color: k. c = 0 or: [c = 16rFFFFFF]])) to beTrue
  ]
  testDeskChoiceExceptInMono [
    (self expect: ((self theme: 'desk vert') color: #deskA)) to equal: 16r3B8A58.
    (self expect: ((self theme: 'desk ardoise') color: #deskB)) to equal: 16r4A4A6A.
    (self expect: ((self theme: 'variant gem
desk vert') color: #deskA)) to equal: 16rFFFFFF
  ]
  testScaleAppliesToMetricsAndFonts [
    | t |
    t := self theme: ''.
    (self expect: (t metric: #scrollW)) to equal: 16.
    (self expect: (t font: #code) size) to equal: 12.
    t := self theme: 'scale 1.5
codeSize 14'.
    (self expect: (t px: 12)) to equal: 18.
    (self expect: (t metric: #menubarH)) to equal: 30.
    (self expect: (t font: #code) size) to equal: 21.
    t := t withDeviceScale: 2.
    (self expect: (t metric: #menubarH)) to equal: 60
  ]
  testUnknownTokenIsAnError [ (self expect: [(self theme: '') color: #zorglub]) to raise: UiSettingsError ]
  "attributs des vues (Theme) -> couleurs Monolithe"
  testCellColors [
    | t c |
    t := self theme: ''.
    (self expect: (t cellColors: Attr plain)) to equal: {0. 16rFFFFFF. false. false}.
    c := t cellColors: Theme current selectedFocus.
    (self expect: c first) to equal: (t color: #selText).
    (self expect: (c at: 2)) to equal: (t color: #sel).
    (self expect: (c at: 3)) to beTrue.
    c := t cellColors: Attr inverse.
    (self expect: c first) to equal: (t color: #selOffText).
    (self expect: (c at: 2)) to equal: (t color: #selOff).
    "blanc vif pensé pour un terminal sombre : lisible sur le papier blanc"
    (self expect: (t cellColors: Theme current titleFocus) first) to equal: 0.
    (self expect: ((t cellColors: Attr underline) at: 4)) to beTrue.
    (self expect: (t cellColors: Attr dim) first) to equal: (Color mix: 0 with: 16rFFFFFF alpha: 110)
  ]
  testCellColorsInMono [
    | t |
    t := self theme: 'variant gem'.
    #(0 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 100 232 255) do: [:i |
      {Attr fg: i. Attr bg: i. Attr fg: i bg: 15 - (i \\ 16). (Attr fg: i) + Attr inverse} do: [:a | | c |
        c := t cellColors: a.
        (self expect: ({0. 16rFFFFFF} includes: c first)) to beTrue.
        (self expect: c first ~= (c at: 2)) to beTrue]]
  ]
  testCube256 [
    | t |
    t := self theme: 'variant nuit'.
    (self expect: ((t cellColors: (Attr bg: 196)) at: 2)) to equal: 16rFF0000.
    (self expect: ((t cellColors: (Attr bg: 244)) at: 2)) to equal: 16r808080
  ]
]

TestCase subclass: CellPainterTest [
  | painter screen canvas |
  CellPainterTest class >> defaultTimeoutMs [ ^600000 ]
  setUp [
    painter := CellPainter theme: (MonolitheTheme settings: UiSettings new).
    screen := Screen width: 12 height: 3.
    canvas := Canvas on: screen.
    canvas fill: screen bounds attr: Attr plain
  ]
  paper [ ^painter theme color: #paper ]
  "pixels de la cellule (x, y) différents du papier"
  inkIn: x y: y [
    | r n |
    r := painter rectX: x y: y columns: 1. n := 0.
    r top to: r bottom - 1 do: [:py | r left to: r right - 1 do: [:px | (painter form pixelAtX: px y: py) = self paper ifFalse: [n := n + 1]]].
    ^n
  ]
  testFirstPaintCoversEverything [
    | r |
    r := painter paint: screen.
    (self expect: r size) to equal: 1.
    (self expect: r first) to equal: painter form bounds.
    (self expect: painter form bounds width) to equal: 12 * painter cellWidth.
    (self expect: (self inkIn: 0 y: 0)) to equal: 0
  ]
  testOnlyChangedCellsAreRepainted [
    | r |
    painter paint: screen.
    canvas text: 'M' x: 4 y: 1 attr: Attr plain.
    r := painter paint: screen.
    (self expect: r asArray) to equal: {painter rectX: 4 y: 1 columns: 1}.
    (self expect: (self inkIn: 4 y: 1)) to beGreaterThan: 5.
    (self expect: (painter paint: screen) isEmpty) to beTrue
  ]
  "style ui : seulement à l'écran natif (Canvas ui:) ; le terminal garde l'attribut tel quel"
  testUiStyleIsNativeOnly [
    | s |
    (self expect: (canvas ui: 5)) to equal: 5.
    s := Screen width: 4 height: 1. s collectDecorations.
    (self expect: ((Canvas on: s) ui: 5)) to equal: (5 bitOr: Attr ui).
    (self expect: (Attr describe: Attr ui + Attr system)) to equal: 'ui,system'
  ]
  "une suite en style ui est dessinée dans la police de l'interface : autres pixels que le code ;
   un mot après deux blancs garde sa colonne ; ▸ seul est un triangle"
  testUiRunsUseTheInterfaceFont [
    | code ui |
    canvas text: 'Mimi' x: 0 y: 0 attr: Attr plain.
    painter paint: screen.
    code := painter form copyRect: (painter rectX: 0 y: 0 columns: 4).
    canvas text: 'Mimi' x: 0 y: 0 attr: Attr ui.
    painter paint: screen.
    ui := painter form copyRect: (painter rectX: 0 y: 0 columns: 4).
    (self expect: (code samePixelsAs: ui)) to beFalse.
    canvas text: 'ab        x' x: 0 y: 1 attr: Attr ui.
    painter paint: screen.
    #(3 4 5 6 7 8 9) do: [:x | (self expect: (self inkIn: x y: 1)) to equal: 0].
    (self expect: (self inkIn: 10 y: 1)) to beGreaterThan: 3.
    canvas text: 'a   ' , (String fromCodePoints: #(16r25B8)) x: 0 y: 2 attr: Attr ui.
    painter paint: screen.
    (self expect: (self inkIn: 4 y: 2)) to beGreaterThan: 3
  ]
  "le texte d'une suite est posé par le cache de lignes : mêmes pixels que la police"
  testTextUsesTheCodeFont [
    | f line |
    canvas text: 'Abc' x: 0 y: 0 attr: Attr plain.
    painter paint: screen.
    f := painter theme font: #code.
    line := Form width: 3 * painter cellWidth height: painter cellHeight color: self paper.
    f draw: 'Abc' on: (PixelCanvas on: line) atX: 0 y: 0 ink: 0 paper: self paper.
    (self expect: (painter form copyRect: line bounds) bits) to equal: line bits
  ]
  "deux filets voisins se raccordent : la rangée du milieu est pleine, le haut reste au papier"
  testBoxLinesJoin [
    | cy cx |
    canvas text: (String fromCodePoints: #(16r2500 16r2500 16r252C)) x: 0 y: 1 attr: Attr plain.
    canvas text: (String fromCodePoints: #(16r2502)) x: 2 y: 2 attr: Attr plain.
    painter paint: screen.
    cy := painter cellHeight // 2 + painter cellHeight.
    0 to: 2 * painter cellWidth + (painter cellWidth // 2) do: [:x |
      (self expect: (painter form pixelAtX: x y: cy - 1) = 0 | ((painter form pixelAtX: x y: cy) = 0)) to beTrue].
    (self expect: (painter form pixelAtX: 3 y: painter cellHeight)) to equal: self paper.
    cx := 2 * painter cellWidth + (painter cellWidth // 2).
    painter cellHeight + (painter cellHeight // 2) + 1 to: 3 * painter cellHeight - 1 do: [:y |
      (self expect: ((painter form pixelAtX: cx - 1 y: y) = 0) | ((painter form pixelAtX: cx y: y) = 0)) to beTrue]
  ]
  testBlocks [
    | r |
    canvas text: (String fromCodePoints: #(16r2588 16r2580 16r2592)) x: 0 y: 0 attr: Attr plain.
    painter paint: screen.
    r := painter rectX: 0 y: 0 columns: 1.
    (self expect: (self inkIn: 0 y: 0)) to equal: r area.
    (self expect: (painter form pixelAtX: painter cellWidth y: 0)) to equal: 0.
    (self expect: (painter form pixelAtX: painter cellWidth y: painter cellHeight - 1)) to equal: self paper.
    (self expect: (painter form pixelAtX: 2 * painter cellWidth y: 0)) to equal: (Color mix: self paper with: 0 alpha: 128)
  ]
  "un caractère large couvre deux cellules ; changer sa seconde moitié repeint les deux"
  testWideCharacter [
    | r |
    canvas text: (String fromCodePoints: #(16r4E2D)) x: 3 y: 0 attr: Attr plain.
    painter paint: screen.
    (self expect: (self inkIn: 3 y: 0) + (self inkIn: 4 y: 0)) to beGreaterThan: 10.
    canvas text: 'x' x: 4 y: 0 attr: Attr plain.
    r := painter paint: screen.
    (self expect: (r anySatisfy: [:q | q left <= (3 * painter cellWidth)])) to beTrue
  ]
  testCursorIsDrawnAndErased [
    | r |
    painter paint: screen.
    screen cursorX: 2 y: 1; showCursor.
    r := painter paint: screen.
    (self expect: r asArray) to equal: {painter rectX: 2 y: 1 columns: 1}.
    (self expect: (painter form pixelAtX: 2 * painter cellWidth y: painter cellHeight)) to equal: 0.
    screen cursorX: 5 y: 1.
    r := painter paint: screen.
    (self expect: (self inkIn: 2 y: 1)) to equal: 0.
    (self expect: (painter form pixelAtX: 5 * painter cellWidth y: painter cellHeight)) to equal: 0.
    screen hideCursor.
    painter paint: screen.
    (self expect: (self inkIn: 5 y: 1)) to equal: 0
  ]
  testColorsFollowTheTheme [
    painter := CellPainter theme: (MonolitheTheme settings: (UiSettings new variant: #nuit; yourself)).
    canvas fill: (Rect x: 0 y: 2 width: 12 height: 1) attr: Theme current status.
    painter paint: screen.
    (self expect: (painter form pixelAtX: 0 y: 0)) to equal: 16r1C1C1C.
    (self expect: (painter form pixelAtX: 0 y: 2 * painter cellHeight)) to equal: (painter theme color: #light)
  ]
  "une rangée reposée de son cache donne exactement les mêmes pixels"
  testRepaintFromCacheIsIdentical [
    | before |
    canvas text: (String fromCodePoints: #(16r250C 16r2500 65 66 16r4E2D 0 67)) x: 0 y: 0 attr: Attr bold.
    canvas text: 'souligné' x: 1 y: 1 attr: Attr underline.
    painter paint: screen.
    before := painter form bits copy.
    screen invalidate.
    (self expect: (painter paint: screen) asArray) to equal: {painter form bounds}.
    (self expect: painter form bits) to equal: before
  ]
  "le cache des rangées garde au plus son budget"
  "les versions d'une ligne qu'on tape (qui ne diffèrent qu'en une cellule) ont chacune leur Form"
  testRowCacheKeepsEachVersionOfALine [
    | a b fa fb |
    a := (1 to: 60) asArray collect: [:i | 97].
    b := a copy. b at: 37 put: 98.
    painter cacheRow: a form: (fa := Form width: 1 height: 1).
    painter cacheRow: b form: (fb := Form width: 2 height: 1).
    (self expect: (painter cachedRow: a)) to beIdenticalTo: fa.
    (self expect: (painter cachedRow: b)) to beIdenticalTo: fb.
    (self expect: (painter cachedRow: a , #(32))) to beNil
  ]
  testRowCacheIsBounded [
    1 to: 400 do: [:i |
      canvas text: 'ligne ' , i printString , ' xxxxx' x: 0 y: i \\ 3 attr: Attr plain.
      painter paint: screen.
      (self expect: painter rowCacheBytes) to beAtMost: painter rowBudget]
  ]
  testResizeRepaintsEverything [
    | r |
    painter paint: screen.
    screen resizeTo: 8 height: 2.
    r := painter paint: screen.
    (self expect: r asArray) to equal: {painter form bounds}.
    (self expect: painter form width) to equal: 8 * painter cellWidth
  ]
]

"le bureau dans une fenêtre native, assistant simulé"
TestCase subclass: NativeCellDeviceTest [
  | device |
  NativeCellDeviceTest class >> defaultTimeoutMs [ ^600000 ]
  setUp [
    device := NativeCellDevice on: DisplaySession simulated settings: UiSettings new.
    device openTitle: 'essai' columns: 20 rows: 6
  ]
  tearDown [ device close ]
  echo: ev [ device session echo: ev ]
  testSizeInCells [
    (self expect: device columns) to equal: 20.
    (self expect: device rows) to equal: 6.
    (self expect: device isNative) to beTrue
  ]
  testKeysPassThrough [
    self echo: #(#key 'a' 97 2 true).
    (self expect: (Key describe: device readEvent)) to equal: 'ctrl+a'
  ]
  testMouseInCells [
    | m |
    self echo: {#mouse. #down. 3 * device painter cellWidth + 1. 2 * device painter cellHeight + 1. 1. 0}.
    m := MouseEvent from: device readEvent.
    (self expect: m x) to equal: 3.
    (self expect: m y) to equal: 2.
    (self expect: m isPress) to beTrue
  ]
  "les mouvements dans une même cellule ne font qu'un événement"
  testMovesInTheSameCellAreDropped [
    self echo: #(#mouse #move 1 1 0 0); echo: #(#mouse #move 2 2 0 0); echo: {#mouse. #move. device painter cellWidth + 1. 1. 0. 0}.
    device session sync.
    (self expect: (MouseEvent from: device readEvent) x) to equal: 0.
    (self expect: (MouseEvent from: device readEvent) x) to equal: 1.
    (self expect: device inputReady) to beFalse
  ]
  testResizeWakesTheDesktop [
    self echo: {#size. 30 * device painter cellWidth. 10 * device painter cellHeight + 5. 1}.
    (self expect: device readEvent) to equal: Key signal.
    (self expect: device columns) to equal: 30.
    (self expect: device rows) to equal: 10
  ]
  "page web : le collage du navigateur devient un collage du terminal ; un texte qui n'en est pas un est ignoré"
  testPasteFromThePage [
    self echo: #(#paste 42); echo: {#paste. 'é', (String with: (Character value: 10)), 'x'}.
    (self expect: device readEvent) to equal: Key pasteStart.
    (self expect: device readEvent) to equal: 233.
    (self expect: device readEvent) to equal: 10.
    (self expect: device readEvent) to equal: 120.
    (self expect: device readEvent) to equal: Key pasteEnd
  ]
  "l'écran de la plateforme : la page web passe par la socket réservée, le binaire par l'assistant"
  testPlatformsKnowTheirDisplay [
    (self expect: (WebPlatform canUnderstand: #displayTransport:)) to beTrue.
    (self expect: (NativePlatform canUnderstand: #displayTransport:)) to beTrue
  ]
  testCloseEndsInput [
    self echo: #(#close).
    (self expect: device readEvent) to equal: -1
  ]
  testWakeUp [
    device wakeUp.
    (self expect: device readEventOrSignal) to equal: Key signal
  ]
  testPresentKeepsTheImageInStep [
    | s |
    s := Screen width: 20 height: 6.
    (Canvas on: s) fill: s bounds attr: Attr plain; text: 'Monolithe' x: 1 y: 1 attr: Attr bold.
    device present: s.
    (self expect: device session remoteChecksum) to equal: (DisplaySimulator checksumOf: device painter form).
    (Canvas on: s) text: '!' x: 10 y: 1 attr: Attr plain.
    device present: s.
    (self expect: device session remoteChecksum) to equal: (DisplaySimulator checksumOf: device painter form)
  ]
  "le bureau entier tourne dans la fenêtre native, puis Ctrl-Q le ferme"
  testDesktopRunsInTheNativeWindow [
    | done p |
    done := Semaphore new.
    p := [[Desktop openOn: device] ensure: [done signal]] fork.
    device session sync.
    [device painter form isNil] whileTrue: [(Delay forMilliseconds: 10) wait].
    self echo: #(#key 'q' 113 2 true).
    done wait.
    (self expect: device session remoteChecksum) to equal: (DisplaySimulator checksumOf: device painter form).
    (self expect: (device painter form bits asSet size)) to beGreaterThan: 1
  ]
]
