"Bureau natif : partie transparente du titre d'une fenêtre (glissé, tampon pas encore prêt) et menus
 surgissants (peinture, style de NeXT). À part de monolithe.st, dont la suite arrive au bout du tas
 du harnais (caches des polices et des rangées)"

TestCase subclass: NativeGlitchesTest [
  | device desktop |
  NativeGlitchesTest class >> defaultTimeoutMs [ ^600000 ]
  setUp [
    device := NativeCellDevice on: DisplaySession simulated settings: UiSettings new.
    device openTitle: 'essai' columns: 70 rows: 24.
    desktop := Desktop on: (Screen width: 70 height: 24).
    desktop device: device
  ]
  tearDown [ device close. Theme current scrollSide: #right ]
  "un événement de souris en pixels, passé par le périphérique puis donné au bureau en cellules"
  pixelMouse: action x: px y: py [
    | ev |
    device handle: (MouseEvent encode: 0 action: action x: px y: py mods: 0).
    [device inputReady] whileTrue: [ev := device readEvent. (Key isMouse: ev) ifTrue: [desktop handleMouse: (MouseEvent from: ev)]]
  ]
  fullRepaintChecksum [
    desktop screen invalidate. desktop invalidate. desktop refresh.
    ^DisplaySimulator checksumOf: device painter form
  ]
  texte: n [ | s | s := WriteStream on: String new. 1 to: n do: [:i | s nextPutAll: 'ligne ' , i printString , ' du texte'; nl]. ^s contents ]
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
]
