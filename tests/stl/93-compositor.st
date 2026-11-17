"Bureau non bloquant, étape 2 : chaque fenêtre dessinée dans son tampon, recopiée par le bureau ;
 l'écran composé est identique au dessin direct (fenêtres superposées, zoom, curseur du texte)"
Eval [ | s d a b direct same t |
  s := Screen width: 60 height: 16.
  d := Desktop on: s.
  t := TextView new. t text: 'bonjour'.
  a := d open: t title: 'A'.
  b := d open: (TextView new text: 'deuxième fenêtre'; yourself) title: 'B'.
  a floatBounds: (Rect x: 2 y: 2 width: 30 height: 8). b floatBounds: (Rect x: 20 y: 5 width: 30 height: 8).
  d relayout.
  d activate: a.
  d draw.
  "dessin direct de référence sur un autre écran"
  direct := Screen width: 60 height: 16.
  [| c | c := Canvas on: direct.
    d windows do: [:w | w drawOn: (c sub: w bounds)]] value.
  same := (2 to: 14) allSatisfy: [:y | (s lineAt: y) = (direct lineAt: y)].
  same printNl.
  {a buffer width. a buffer height} printNl.
  (s isCursorShown) printNl.
  {s cursorX. s cursorY} printNl.
  "dessin partiel de la fenêtre active (une touche) : tampon mis à jour, écran aussi"
  d handleEvent: $X value.
  d drawDamaged.
  ((s lineAt: 3) indexOfSubstring: 'Xbonjour') > 0.
  (s lines detect: [:l | (l indexOfSubstring: 'Xbonjour') > 0] ifNone: [nil]) notNil printNl.
  "zoom : seule la fenêtre active, à la taille de la zone"
  d toggleZoom. d draw.
  {a buffer width. a buffer height} printNl.
  ((s lineAt: 1) indexOfSubstring: '═ A ═') > 0
]
