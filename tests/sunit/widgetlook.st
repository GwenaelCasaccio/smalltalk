"IHM native, étape 7 : décorations des composants (Screen>>decorate:…, Canvas>>decorate:rect:data:)
 et look Monolithe en pixels (st/kernel/91-widgetlook.st)"
TestCase subclass: DecorationTest [
  | screen |
  setUp [ screen := Screen width: 20 height: 6. screen collectDecorations ]
  "un écran de terminal ne note rien : aucun coût pour le bureau en cellules"
  testTerminalScreenKeepsNothing [
    | s |
    s := Screen width: 10 height: 2.
    (Canvas on: s) decorate: #button rect: (Rect x: 0 y: 0 width: 4 height: 1) data: #().
    (self expect: s isDecorating) to beFalse.
    (self expect: s decorations) to beNil
  ]
  testCanvasTranslatesAndClips [
    | c d |
    c := (Canvas on: screen) sub: (Rect x: 5 y: 2 width: 4 height: 3).
    c decorate: #check rect: (Rect x: 1 y: 1 width: 6 height: 1) data: #(true #normal).
    d := screen decorations first.
    (self expect: (d at: 2)) to equal: (Rect x: 6 y: 3 width: 6 height: 1).
    (self expect: (d at: 3)) to equal: (Rect x: 6 y: 3 width: 3 height: 1).
    (self expect: (d at: 4)) to equal: #(true #normal)
  ]
  "un remplissage à côté garde une décoration, un remplissage qui en couvre une partie la coupe, un
   remplissage qui la couvre l'efface"
  testFillCutsOrRemoves [
    (Canvas on: screen) decorate: #button rect: (Rect x: 2 y: 1 width: 6 height: 1) data: #('OK' #normal #button).
    (Canvas on: screen) fill: (Rect x: 0 y: 1 width: 2 height: 1) attr: Attr plain.
    (self expect: (screen decorations first at: 3)) to equal: (Rect x: 2 y: 1 width: 6 height: 1).
    (Canvas on: screen) fill: (Rect x: 0 y: 1 width: 3 height: 1) attr: Attr plain.
    (self expect: (screen decorations first at: 3)) to equal: (Rect x: 3 y: 1 width: 5 height: 1).
    (self expect: (screen decorations first at: 2)) to equal: (Rect x: 2 y: 1 width: 6 height: 1).
    (Canvas on: screen) fill: (Rect x: 0 y: 0 width: 20 height: 2) attr: Attr plain.
    (self expect: screen decorations isEmpty) to beTrue
  ]
  "une nouvelle décoration au même endroit remplace l'ancienne"
  testRedecorationReplaces [
    (Canvas on: screen) decorate: #check rect: (Rect x: 0 y: 0 width: 3 height: 1) data: #(false #normal).
    (Canvas on: screen) decorate: #check rect: (Rect x: 0 y: 0 width: 3 height: 1) data: #(true #normal).
    (self expect: screen decorations size) to equal: 1.
    (self expect: (screen decorations first at: 4)) to equal: #(true #normal)
  ]
  "la composition d'un tampon de fenêtre emporte ses décorations, décalées et coupées"
  testBlitCarriesDecorations [
    | buf |
    buf := Screen width: 8 height: 3. buf collectDecorations.
    (Canvas on: buf) decorate: #radio rect: (Rect x: 1 y: 1 width: 3 height: 1) data: #(true #normal).
    (Canvas on: screen) decorate: #check rect: (Rect x: 11 y: 2 width: 3 height: 1) data: #(false #normal).
    screen blit: buf x: 10 y: 1 clip: (Rect x: 0 y: 0 width: 13 height: 6).
    (self expect: screen decorations size) to equal: 2.
    "la case de l'écran ne garde que sa colonne hors de la fenêtre"
    (self expect: (screen decorations first at: 3)) to equal: (Rect x: 13 y: 2 width: 1 height: 1).
    (self expect: (screen decorations last at: 2)) to equal: (Rect x: 11 y: 2 width: 3 height: 1).
    (self expect: (screen decorations last at: 3)) to equal: (Rect x: 11 y: 2 width: 2 height: 1).
    (self expect: screen decorations last first) to equal: #radio
  ]
  "chaque composant note sa décoration et son état"
  testWidgetsDecorate [
    | b k r p kinds |
    b := Button label: 'OK'. b x: 0 y: 0 width: 8 height: 1. b focused: true.
    k := Checkbox label: 'Activer' value: true. k x: 0 y: 1 width: 12 height: 1.
    r := RadioSet options: #('a' 'b'). r x: 0 y: 2 width: 8 height: 2. r select: 2.
    p := ProgressBar new total: 10; value: 5; yourself. p x: 0 y: 4 width: 20 height: 1.
    {b. k. r. p} do: [:v | v drawOn: ((Canvas on: screen) sub: v bounds)].
    kinds := screen decorations collect: [:d | d first].
    (self expect: kinds asArray) to equal: #(#button #check #radio #radio #progress).
    (self expect: ((screen decorations at: 1) at: 4)) to equal: #('OK' #focus #button).
    (self expect: ((screen decorations at: 2) at: 4)) to equal: #(true #normal).
    (self expect: ((screen decorations at: 4) at: 4) first) to beTrue.
    (self expect: ((screen decorations at: 5) at: 4) first) to equal: 500
  ]
]

TestCase subclass: PixelLookTest [
  PixelLookTest class >> defaultTimeoutMs [ ^600000 ]
  painter: variant [ ^CellPainter theme: (MonolitheTheme settings: (UiSettings new variant: variant; yourself)) ]
  "un écran de 16 × 2 avec une décoration, peint ; rend le peintre"
  paint: kind data: d variant: v [
    | s p |
    s := Screen width: 16 height: 2. s collectDecorations.
    (Canvas on: s) fill: s bounds attr: Attr plain.
    (Canvas on: s) decorate: kind rect: (Rect x: 1 y: 0 width: (kind == #button | (kind == #progress) ifTrue: [10] ifFalse: [3]) height: 1) data: d.
    p := self painter: v.
    p paint: s.
    ^p
  ]
  region: p [ ^p form copyRect: (p pixelsOf: (Rect x: 1 y: 0 width: 10 height: 1)) ]
  testButtonHasTheFaceAndTheLabel [
    | p f |
    p := self paint: #button data: #('OK' #normal #button) variant: #platine.
    f := self region: p.
    (self expect: (f bits includes: 16rBD)) to beTrue.
    (self expect: (f pixelAtX: 1 y: 0)) to equal: 0
  ]
  "les états se voient : focus, désactivé, par défaut ; coché ou non ; choisi ou non"
  testStatesDiffer [
    #(#(#button #('OK' #normal #button) #('OK' #focus #button))
      #(#button #('OK' #normal #button) #('OK' #disabled #button))
      #(#button #('OK' #normal #button) #('OK' #normal #default))
      #(#check #(false #normal) #(true #normal))
      #(#check #(false #normal) #(false #focus))
      #(#radio #(false #normal) #(true #normal))
      #(#switch #(false #normal) #(true #normal))
      #(#progress #(0 0) #(600 0))
      #(#progress #(nil 0) #(nil 3))) do: [:e |
        (self expect: (self region: (self paint: e first data: (e at: 2) variant: #platine)) bits
          = (self region: (self paint: e first data: (e at: 3) variant: #platine)) bits) to beFalse]
  ]
  "en GEM 1 bit, les marques n'ont que du noir et du blanc"
  testMonoMarksAreBlackAndWhite [
    #(#(#check #(true #normal)) #(#radio #(true #normal)) #(#switch #(true #focus)) #(#progress #(500 0))) do: [:e | | f |
      f := self region: (self paint: e first data: (e at: 2) variant: #gem).
      0 to: f height - 1 do: [:y | 0 to: f width - 1 do: [:x | | c |
        c := f pixelAtX: x y: y.
        (self expect: (c = 0 or: [c = 16rFFFFFF])) to beTrue]]]
  ]
  "une décoration effacée (remplissage) rend ses cellules"
  testRemovedDecorationIsRepainted [
    | s p before |
    s := Screen width: 16 height: 2. s collectDecorations.
    (Canvas on: s) fill: s bounds attr: Attr plain.
    p := self painter: #platine.
    p paint: s.
    before := p form bits copy.
    (Canvas on: s) decorate: #button rect: (Rect x: 1 y: 0 width: 10 height: 1) data: #('OK' #normal #button).
    (self expect: (p paint: s) isEmpty) to beFalse.
    (self expect: p form bits = before) to beFalse.
    (Canvas on: s) fill: s bounds attr: Attr plain.
    p paint: s.
    (self expect: p form bits) to equal: before
  ]
  "repeindre les cellules sous une décoration la redessine"
  testDecorationSurvivesCellRepaint [
    | s p with |
    s := Screen width: 16 height: 2. s collectDecorations.
    (Canvas on: s) fill: s bounds attr: Attr plain.
    (Canvas on: s) decorate: #check rect: (Rect x: 1 y: 0 width: 3 height: 1) data: #(true #normal).
    p := self painter: #platine.
    p paint: s.
    with := p form bits copy.
    s invalidate.
    p paint: s.
    (self expect: p form bits) to equal: with
  ]
  "empreinte de toutes les décorations, dans tous les états et les trois variantes (à revoir et à
   reprendre si le look change exprès)"
  testFingerprint [
    | h |
    h := 0.
    #(#platine #nuit #gem) do: [:v |
      #(#(#button #('Annuler' #normal #button)) #(#button #('OK' #focus #default)) #(#button #('Inactif' #disabled #button))
        #(#check #(true #normal)) #(#check #(false #focus)) #(#radio #(true #normal)) #(#radio #(false #disabled))
        #(#switch #(true #normal)) #(#switch #(false #normal)) #(#progress #(250 0)) #(#progress #(nil 2))) do: [:e |
          h := (h * 31 + (DisplaySimulator checksumOf: (self region: (self paint: e first data: (e at: 2) variant: v)))) \\ 4294967296]].
    (self expect: h) to equal: 1140402012
  ]
]

"zone en pixels (épique #522, étape 9) : programme de dessin enregistré à la taille en pixels des
 cellules, rejoué par l'hôte ; texte de repli au terminal"
TestCase subclass: PixelZoneTest [
  zone [
    ^PixelView draw: [:p |
      p clear: 16rFFFFFF.
      p fill: (Rect x: 4 y: 4 width: 10 height: 6) color: 16rC8102E.
      p frame: (Rect x: 0 y: 0 width: p width height: p height) color: 0.
      p text: 'Zone' x: 20 y: 2 role: #sans size: 12 color: 0]
  ]
  testRecordedAtTheSizeOfTheCells [
    | s v d |
    s := Screen width: 20 height: 6. s collectDecorations.
    v := self zone.
    v bounds: (Rect x: 2 y: 1 width: 10 height: 3).
    v drawOn: ((Canvas on: s) sub: v bounds).
    d := s decorations detect: [:e | e first == #pixels].
    (self expect: (d at: 2)) to equal: (Rect x: 2 y: 1 width: 10 height: 3).
    (self expect: ((d at: 4) copyFrom: 1 to: 2)) to equal: {10 * PixelView cellPixels first. 3 * PixelView cellPixels last}.
    (self expect: ((d at: 4) at: 3) size) to equal: 4.
    (self expect: (PixelLook isValid: #pixels data: (d at: 4))) to beTrue
  ]
  "rejoué en pixels : la couleur du rectangle là où il est, à l'échelle du rectangle de l'écran"
  testReplayedInPixels [
    | s v p f r |
    s := Screen width: 20 height: 6. s collectDecorations.
    (Canvas on: s) fill: s bounds attr: Attr plain.
    v := self zone.
    v bounds: (Rect x: 2 y: 1 width: 10 height: 3).
    v drawOn: ((Canvas on: s) sub: v bounds).
    p := CellPainter theme: MonolitheTheme default.
    p paint: s.
    r := p pixelsOf: v bounds.
    f := p form.
    (self expect: (f pixelAtX: r x + (6 * r width quo: v pixelWidth) y: r y + (6 * r height quo: v pixelHeight))) to equal: 16rC8102E.
    (self expect: (f pixelAtX: r x y: r y)) to equal: 0
  ]
  testTerminalShowsTheFallback [
    | s v |
    s := Screen width: 20 height: 2.
    v := self zone.
    v alt: 'graphique'.
    v bounds: s bounds.
    v drawOn: (Canvas on: s).
    (self expect: ((s lineAt: 0) startsWith: 'graphique')) to beTrue.
    v fallback: [:c | c text: 'repli' x: 0 y: 0 width: c width attr: 0].
    v drawOn: (Canvas on: s).
    (self expect: ((s lineAt: 0) startsWith: 'repli')) to beTrue
  ]
  "données d'une VM enfant : opérations vérifiées, tailles bornées"
  testPixelDataIsChecked [
    (self expect: (PixelLook isValid: #pixels data: #(10 10 #(#(#fill 0 0 5 5 255))))) to beTrue.
    (self expect: (PixelLook isValid: #pixels data: #(10 10 #(#(#fill 0 0 5 5 -1))))) to beFalse.
    (self expect: (PixelLook isValid: #pixels data: #(0 10 #()))) to beFalse.
    (self expect: (PixelLook isValid: #pixels data: #(10 10 #(#(#text 0 0 'x' #serif 12 0))))) to beFalse.
    (self expect: (PixelLook isValid: #pixels data: #(10 10 #(#(#frame 0 0 5 5 0 0))))) to beFalse.
    (self expect: (PixelLook isValid: #pixels data: #(10 10 #(#(#eval 'Smalltalk'))))) to beFalse.
    (self expect: (PixelLook isValid: #pixels data: {10. 10. Array new: 4097 withAll: #(#fill 0 0 1 1 0)})) to beFalse.
    (self expect: (PixelLook isValid: #pixels data: {10. 10. {{#image. 0. 0. 2. 2. {2. 2. ByteArray new: 12}}}})) to beTrue.
    (self expect: (PixelLook isValid: #pixels data: {10. 10. {{#image. 0. 0. 2. 2. {2. 2. ByteArray new: 11}}}})) to beFalse
  ]
  "les graphiques du Tableur passent par la zone en pixels"
  testChartWindowUsesThePixelZone [
    | s v |
    s := Screen width: 30 height: 8. s collectDecorations.
    v := ChartView new source: [#(1 4 9) barChart]; yourself.
    v bounds: s bounds.
    v drawOn: (Canvas on: s).
    (self expect: (s decorations anySatisfy: [:e | e first == #pixels and: [PixelLook isValid: #pixels data: (e at: 4)]])) to beTrue.
    (self expect: (s decorations anySatisfy: [:e | e first == #chart])) to beFalse
  ]
]

"texte proportionnel (épique #522, étape 10) : vraies largeurs des glyphes, coupure en pixels,
 sélection et curseur ; le code reste en chasse fixe"
TestCase subclass: ProseViewTest [
  view: aString width: w height: h [
    | v |
    v := ProseView text: aString.
    v bounds: (Rect x: 0 y: 0 width: w height: h).
    ^v
  ]
  testGlyphsHaveTheirOwnWidths [
    | v l |
    v := self view: 'iiiiMMMM' width: 30 height: 2.
    l := v layout first.
    (self expect: (v xOf: 4 in: l) - (v xOf: 0 in: l) < ((v xOf: 8 in: l) - (v xOf: 4 in: l))) to beTrue
  ]
  "coupure aux espaces, chaque ligne dans la largeur en pixels"
  testLinesAreWrappedInPixels [
    | v lines |
    v := self view: 'un texte assez long pour tenir sur plusieurs lignes de la zone' width: 12 height: 8.
    lines := v layout.
    (self expect: lines size) to beGreaterThan: 1.
    lines do: [:l | (self expect: (v xOf: (l at: 2) in: l)) to beAtMost: v pixelWidth].
    (self expect: ((lines collect: [:l | v text copyFrom: (l at: 1) + 1 to: (l at: 2)]) allSatisfy: [:s | (s startsWith: ' ') not])) to beTrue
  ]
  testTitlesAndBullets [
    | v lines |
    v := self view: '# Titre
- point
texte' width: 30 height: 6.
    lines := v layout.
    (self expect: lines size) to equal: 3.
    (self expect: (lines first at: 4)) to beGreaterThan: (lines last at: 4).
    (self expect: ((lines at: 2) at: 7)) to beTrue.
    (self expect: ((lines at: 2) at: 5)) to beGreaterThan: (lines last at: 5)
  ]
  "le point d'une position redonne la position"
  testIndexAtAPointIsExact [
    | v l |
    v := self view: 'Wilma mange une pomme' width: 30 height: 2.
    l := v layout first.
    0 to: v text size do: [:i | (self expect: (v indexAtX: (v xOf: i in: l) y: 2)) to equal: i]
  ]
  testSelectionWithMouseAndKeys [
    | v |
    v := self view: 'Wilma mange une pomme' width: 30 height: 2.
    v handleMouse: (MouseEvent button: 0 action: 0 x: 0 y: 0).
    (self expect: v caret) to equal: 0.
    v handleKey: Key right + 16777216; handleKey: Key right + 16777216.
    (self expect: v selectedText) to equal: 'Wi'.
    v handleKey: 67108864 + $c value.
    (self expect: TextView clipboard) to equal: 'Wi'.
    v handleKey: Key end.
    (self expect: v selection) to equal: #(21 21).
    v handleKey: 67108864 + $a value.
    (self expect: v selectedText) to equal: 'Wilma mange une pomme'
  ]
  "décoré : des opérations vérifiées ; la sélection est un fond sous son texte"
  testDecorationIsChecked [
    | s v d |
    s := Screen width: 30 height: 3. s collectDecorations.
    v := self view: 'Wilma mange une pomme' width: 30 height: 3.
    v select: 0 to: 5.
    v drawOn: (Canvas on: s).
    d := s decorations detect: [:e | e first == #pixels].
    (self expect: (PixelLook isValid: #pixels data: (d at: 4))) to beTrue.
    (self expect: (((d at: 4) at: 3) anySatisfy: [:op | op first == #text and: [op size = 8 and: [(op at: 4) = 'Wilma']]])) to beTrue
  ]
  testTerminalShowsTheTextInCells [
    | s v |
    s := Screen width: 10 height: 3.
    v := self view: 'abcdefghijklm
z' width: 10 height: 3.
    v drawOn: (Canvas on: s).
    (self expect: (s lineAt: 0)) to equal: 'abcdefghij'.
    (self expect: (s lineAt: 1)) to equal: 'klm'.
    (self expect: (s lineAt: 2)) to equal: 'z'
  ]
]
