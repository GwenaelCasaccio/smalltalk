Eval [
  | d s w1 w2 w3 t l r f6 click press drag release show |
  f6 := Key function: 6.
  press := [:x :y | d handleEvent: (MouseEvent encode: 0 action: 0 x: x y: y mods: 0)].
  drag := [:x :y | d handleEvent: (MouseEvent encode: 0 action: 2 x: x y: y mods: 0)].
  release := [:x :y | d handleEvent: (MouseEvent encode: 0 action: 1 x: x y: y mods: 0)].
  show := [d draw. Transcript showCr: d screen text; showCr: '----'].
  s := Screen width: 40 height: 12.
  d := Desktop on: s.
  d area printNl.

  "--- fenêtres flottantes"
  t := TextView new. t text: 'bonjour'.
  w1 := d open: t title: 'Un'.
  l := ListView new. l items: #('a' 'b' 'c').
  w2 := d open: (SplitView horizontal: {l. Label text: 'info'}) title: 'Deux'.
  (d windows collect: [:w | w title]) printNl.
  w1 floatBounds printNl.
  w2 floatBounds printNl.
  (d active == w2) printNl.
  w2 isActive printNl.
  w1 isActive printNl.
  show value.
  "focus : la liste de la fenêtre active ; Tab/F6 parcourent les vues focalisables"
  (w2 focusView == l) printNl.
  l hasFocus printNl.
  t hasFocus printNl.
  d handleEvent: Key down.
  l selectedItem printNl.
  "F8 : fenêtre suivante"
  d handleEvent: (Key function: 8).
  d active title printNl.
  t hasFocus printNl.
  l hasFocus printNl.
  d handleEvent: $!value.
  t text printNl.
  "déplacer / redimensionner au clavier"
  d handleEvent: (Key withShift: (Key withAlt: Key right)).
  w1 floatBounds printNl.
  d handleEvent: (Key withCtrl: (Key withAlt: Key down)).
  w1 floatBounds printNl.
  "bords de la zone : pas de débordement"
  20 timesRepeat: [d handleEvent: (Key withShift: (Key withAlt: Key right))].
  w1 floatBounds printNl.
  "souris : clic sur une fenêtre = activation, glisser le titre = déplacement"
  press value: (w2 bounds x + 5) value: w2 bounds y.
  d active title printNl.
  drag value: 3 value: 2.
  release value: 3 value: 2.
  w2 floatBounds printNl.
  "glisser le coin = redimensionnement"
  press value: w2 bounds right - 1 value: w2 bounds bottom - 1.
  drag value: 30 value: 9.
  release value: 30 value: 9.
  w2 floatBounds printNl.
  "clic dans la liste : sélection dans la fenêtre"
  press value: w2 bounds x + 1 value: w2 bounds y + 3.
  release value: w2 bounds x + 1 value: w2 bounds y + 3.
  l selectedItem printNl.
  show value.

  "--- zoom"
  d handleEvent: (Key function: 3).
  d isZoomed printNl.
  w2 bounds printNl.
  d handleEvent: (Key function: 3).
  w2 bounds printNl.

  "--- pavage"
  w3 := d open: (Label text: 'trois') title: 'Trois'.
  d handleEvent: (Key function: 2).
  d mode printNl.
  d tiles printNl.
  (d windows collect: [:w | w bounds]) printNl.
  show value.
  "fenêtre voisine, échange, orientation"
  d active title printNl.
  d handleEvent: (Key withAlt: Key left).
  d active title printNl.
  d handleEvent: (Key withShift: (Key withAlt: Key right)).
  d tiles printNl.
  d handleEvent: (Key withAlt: 114).
  d tiles printNl.
  d handleEvent: (Key withAlt: 114).
  "redimensionnement au clavier"
  (d windows collect: [:w | w bounds width]) printNl.
  d handleEvent: (Key withCtrl: (Key withAlt: Key right)).
  (d windows collect: [:w | w bounds width]) printNl.
  "glisser une frontière"
  r := (d windowTitled: 'Un') bounds.
  press value: r right - 1 value: r y + 2.
  drag value: 12 value: r y + 2.
  release value: 12 value: r y + 2.
  (d windowTitled: 'Un') bounds width printNl.
  "glisser un titre sur une autre fenêtre = échange"
  press value: (d windowTitled: 'Un') bounds x + 3 value: 1.
  release value: (d windowTitled: 'Deux') bounds x + 3 value: (d windowTitled: 'Deux') bounds y + 2.
  d tiles printNl.
  "retour au flottant : les géométries flottantes sont retrouvées"
  d handleEvent: (Key function: 2).
  (w2 bounds = w2 floatBounds) printNl.
  w2 floatBounds printNl.

  "--- fermeture"
  d close: w2.
  (d windows collect: [:w | w title]) printNl.
  d tiles printNl.
  d handleEvent: (Key function: 4).
  (d windows collect: [:w | w title]) printNl.
  d tiles printNl.
  "clic sur ×"
  d close: d active.
  d windows size printNl.
  d tiles printNl.

  "--- menus"
  "a digit no application takes (Files has Z)"
  Desktop registerTool: '7 notes' action: [:desk | desk open: TextView new title: 'Notes'].
  d handleEvent: (Key function: 10).
  d overlay isNil not printNl.
  show value.
  d handleEvent: $A value.
  d handleEvent: $7 value.
  d overlay isNil printNl.
  d active title printNl.
  "menu contextuel au clic droit, choix à la souris"
  d handleEvent: (MouseEvent encode: 2 action: 0 x: 5 y: 4 mods: 0).
  (d overlay entries collect: [:e | e key]) printNl.
  "Zoom : après Couper, Copier, Coller, Tout sélectionner (vue de texte)"
  d handleEvent: (MouseEvent encode: 0 action: 0 x: 7 y: 9 mods: 0).
  d handleEvent: (MouseEvent encode: 0 action: 1 x: 7 y: 9 mods: 0).
  d isZoomed printNl.
  d handleEvent: (Key function: 3).
  "Échap ferme le menu"
  d handleEvent: (Key withAlt: 109).
  d handleEvent: Key escape.
  d overlay isNil printNl.
  "barre du haut : clic sur ≡ et sur un titre"
  d open: (Label text: 'x') title: 'X'.
  press value: 5 value: 0.
  d active title printNl.
  press value: 1 value: 0.
  d overlay isNil not printNl.
  press value: 39 value: 11.
  d overlay isNil printNl.
  "close button"
  r := d active bounds.
  press value: r right - 3 value: r y.
  (d windows collect: [:w | w title]) printNl.

  "--- les erreurs n'arrêtent pas le bureau"
  w1 := d open: (Label text: 'e') title: 'Err'.
  w1 onKey: [:ev | ev = 120 ifTrue: [nil foo]. false].
  d dispatch: 120.
  d message printNl.
  d dispatch: 121.
  d message printNl.
  "aide, Ctrl-Q"
  d handleEvent: (Key function: 1).
  d active title printNl.
  d isQuitting printNl.
  d handleEvent: (Key withCtrl: 113).
  d isQuitting printNl.
  "rendu : seules les cellules modifiées"
  d draw. s render.
  d draw. s render.
  s lastCells printNl.

  "--- redessin partiel : seule la fenêtre active, même résultat qu'un redessin complet"
  s := Screen width: 40 height: 12.
  d := Desktop on: s.
  t := TextView new.
  w1 := d open: (Label text: 'fond') title: 'Fond'.
  w2 := d open: t title: 'Texte'.
  d drawDamaged.
  d damage printNl.
  d handleEvent: 97.
  d damage printNl.
  d drawDamaged.
  r := s text.
  d invalidate; drawDamaged.
  (s text = r) printNl.
  (r includesSubstring: '║a') printNl.
  d handleEvent: (Key function: 8).
  d damage printNl.
  d drawDamaged.
  d handleEvent: (MouseEvent encode: 5 action: 0 x: w2 bounds x + 2 y: w2 bounds y + 2 mods: 0).
  d damage printNl.
  d drawDamaged.
  d message: 'info'.
  d damage printNl
]
