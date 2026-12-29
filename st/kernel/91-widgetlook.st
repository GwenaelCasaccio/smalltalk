"Noyau : look Monolithe des composants (IHM native, étape 7). Les vues notent sur leurs cellules une
 décoration ({genre. rectangle. clip. données}, Screen>>decorate:…) ; l'écran natif peint d'abord les
 cellules, puis les décorations par-dessus, opaques, au pixel : bouton en relief de NeXT (libellé en
 Helvetica, cadre noir du bouton par défaut, filet jaune du focus), case en croix du GEM, radio en
 losange, interrupteur, barre de progression. Au terminal, rien ne change."
Object subclass: PixelLook [
  | theme form cellW cellH |
  PixelLook class >> theme: t cellWidth: w height: h [ ^self basicNew setTheme: t cellWidth: w height: h ]
  PixelLook class >> kinds [ ^#(#button #check #switch #radio #progress #scroll #menu #wtitle #wframe #wedge #shadow #menubar #dock #deskicon #chart #slidetext #eventblock #tab #squiggle #peercaret #slider #toolbutton #image #pixels) ]
  setTheme: t cellWidth: w height: h [ theme := t. cellW := w. cellH := h ]

  "--- décorations d'une autre VM (fenêtre distante) : rectangles en tableaux pour le Wire, puis
   vérifiées à l'arrivée — genre que dessine une fenêtre, données de la forme attendue, rectangles
   dans le tampon, au plus 4096 — sinon refusées en entier (nil)"
  PixelLook class >> encode: decorations [
    ^(decorations collect: [:d | {d first. self rectArray: (d at: 2). self rectArray: (d at: 3). d at: 4}]) asArray
  ]
  PixelLook class >> rectArray: r [ ^{r x. r y. r width. r height} ]
  PixelLook class >> decode: list in: bounds [
    | out |
    (list isArray and: [list size <= 4096]) ifFalse: [^nil].
    out := OrderedCollection new.
    list do: [:e | | r k |
      (e isArray and: [e size = 4]) ifFalse: [^nil].
      r := self rectFrom: (e at: 2). k := self rectFrom: (e at: 3).
      (r isNil or: [k isNil]) ifTrue: [^nil].
      (r width <= 1000 and: [r height <= 1000 and: [(k intersect: bounds) = k and: [k isEmpty not]]]) ifFalse: [^nil].
      (self isValid: e first data: (e at: 4)) ifFalse: [^nil].
      out add: {e first. r. k. e at: 4}].
    ^out
  ]
  PixelLook class >> rectFrom: a [
    (a isArray and: [a size = 4 and: [a allSatisfy: [:n | n isInteger and: [n between: -10000 and: 10000]]]]) ifFalse: [^nil].
    ((a at: 3) >= 0 and: [(a at: 4) >= 0]) ifFalse: [^nil].
    ^Rect x: (a at: 1) y: (a at: 2) width: (a at: 3) height: (a at: 4)
  ]
  "données d'un genre qu'une fenêtre peut noter (pas le bureau : barre des menus, Dock, icônes)"
  PixelLook class >> isValid: kind data: d [
    | str sym bool int |
    str := [:x | x isString and: [x size <= 1000]].
    sym := [:x | x isSymbol].
    bool := [:x | x == true or: [x == false]].
    int := [:x | x isInteger and: [x between: -100000 and: 100000]].
    d isArray ifFalse: [^false].
    kind == #button ifTrue: [^d size = 3 and: [(str value: d first) and: [(sym value: (d at: 2)) and: [sym value: (d at: 3)]]]].
    (#(#check #switch #radio) includes: kind) ifTrue: [^d size = 2 and: [(bool value: d first) and: [sym value: (d at: 2)]]].
    kind == #progress ifTrue: [^d size = 2 and: [(d first isNil or: [(int value: d first) and: [d first between: 0 and: 1000]]) and: [int value: (d at: 2)]]].
    kind == #scroll ifTrue: [^d size = 2 and: [(int value: d first) and: [int value: (d at: 2)]]].
    "graphique (tableur) : #bars ou #line, au plus 1000 valeurs de 0 à 1000"
    kind == #chart ifTrue: [
      ^d size = 2 and: [(#(#bars #line) includes: d first) and: [(d at: 2) isArray and: [(d at: 2) size <= 1000 and: [
        (d at: 2) allSatisfy: [:v | v isInteger and: [v between: 0 and: 1000]]]]]]].
    "gros texte (présentations) : texte, rôle de police, alignement"
    kind == #slidetext ifTrue: [
      ^d size = 3 and: [(str value: d first) and: [(#(#sans #sansBold #code #codeBold) includes: (d at: 2)) and: [#(#left #center) includes: (d at: 3)]]]].
    "bloc d'un événement (agenda) : titre, heure, couleur du calendrier, choisi ?"
    kind == #eventblock ifTrue: [
      ^d size = 4 and: [(str value: d first) and: [(str value: (d at: 2)) and: [(#(#red #green #yellow #blue #magenta #cyan) includes: (d at: 3)) and: [bool value: (d at: 4)]]]]].
    kind == #tab ifTrue: [^d size = 2 and: [(str value: d first) and: [bool value: (d at: 2)]]].
    kind == #squiggle ifTrue: [^d isEmpty].
    "image (ImageView) : largeur, hauteur (1 à 128), octets RGB, ajustement"
    kind == #image ifTrue: [
      ^d size = 4 and: [(d first isInteger and: [d first between: 1 and: 128]) and: [((d at: 2) isInteger and: [(d at: 2) between: 1 and: 128]) and: [
        ((d at: 3) class == ByteArray and: [(d at: 3) size = (d first * (d at: 2) * 3)]) and: [#(#fit #fill #actual) includes: (d at: 4)]]]]].
    "zone en pixels (PixelView) : taille du dessin (1 à 4096), au plus 4096 opérations vérifiées"
    kind == #pixels ifTrue: [
      ^d size = 3 and: [(d first isInteger and: [d first between: 1 and: 4096]) and: [((d at: 2) isInteger and: [(d at: 2) between: 1 and: 4096]) and: [
        (d at: 3) isArray and: [(d at: 3) size <= 4096 and: [(d at: 3) allSatisfy: [:op | self isValidPixelOp: op]]]]]]].
    "bouton d'une barre d'outils (épique #504) : libellé, icône du thème ou nil, état, enfoncé ?"
    kind == #toolbutton ifTrue: [
      ^d size = 4 and: [(str value: d first) and: [((d at: 2) isNil or: [Icons names includes: (d at: 2)]) and: [(sym value: (d at: 3)) and: [bool value: (d at: 4)]]]]].
    "curseur à glisser (épique #504) : position en millièmes, état, orientation"
    kind == #slider ifTrue: [^d size = 3 and: [(int value: d first) and: [(d first between: 0 and: 1000) and: [(sym value: (d at: 2)) and: [#(#horizontal #vertical) includes: (d at: 3)]]]]].
    kind == #peercaret ifTrue: [^d size = 1 and: [#(#red #green #yellow #blue #magenta #cyan) includes: d first]].
    kind == #wtitle ifTrue: [^d size = 3 and: [(str value: d first) and: [(bool value: (d at: 2)) and: [bool value: (d at: 3)]]]].
    kind == #wframe ifTrue: [^d size = 2 and: [(#(#left #right #bottom) includes: d first) and: [bool value: (d at: 2)]]].
    kind == #wedge ifTrue: [^d size = 2 and: [(#(#left #right #top #bottom) includes: d first) and: [bool value: (d at: 2)]]].
    "menu : lignes {libellé. genre. choisi?}, défilement en haut / en bas ; puis (facultatifs) le style
     (#bar : déroulant du GEM, #vertical : menu de NeXT), le titre du menu de NeXT et la hauteur de
     ses rangées en pixels (20 dans les maquettes, sans suivre la grille des cellules)"
    kind == #menu ifTrue: [
      ^(d size = 3 or: [(d size between: 5 and: 6) and: [(#(#bar #vertical) includes: (d at: 4)) and: [((d at: 5) isNil or: [str value: (d at: 5)]) and: [
        d size = 5 or: [(d at: 6) isInteger and: [(d at: 6) between: 4 and: 256]]]]]]) and: [
        (bool value: (d at: 2)) and: [(bool value: (d at: 3)) and: [d first isArray and: [d first size <= 1000 and: [
        d first allSatisfy: [:row | row isArray and: [row size = 3 and: [(str value: row first) and: [(#(#item #sub #disabled #sep) includes: (row at: 2)) and: [bool value: (row at: 3)]]]]]]]]]]].
    ^false
  ]
  "une opération du programme d'une zone en pixels (PixelRecorder)"
  PixelLook class >> isValidPixelOp: op [
    | int rgb n |
    int := [:x | x isInteger and: [x between: -100000 and: 100000]].
    rgb := [:x | x isInteger and: [x between: 0 and: 16rFFFFFF]].
    op isArray ifFalse: [^false].
    n := op size.
    (n >= 1 and: [op first isSymbol]) ifFalse: [^false].
    op first == #fill ifTrue: [^n = 6 and: [((2 to: 5) allSatisfy: [:i | int value: (op at: i)]) and: [rgb value: (op at: 6)]]].
    op first == #frame ifTrue: [^n = 7 and: [((2 to: 5) allSatisfy: [:i | int value: (op at: i)]) and: [(rgb value: (op at: 6)) and: [(op at: 7) isInteger and: [(op at: 7) between: 1 and: 64]]]]].
    op first == #text ifTrue: [
      ^(n = 7 or: [n = 8 and: [rgb value: (op at: 8)]]) and: [(int value: (op at: 2)) and: [(int value: (op at: 3)) and: [((op at: 4) isString and: [(op at: 4) size <= 1000]) and: [
        (#(#sans #sansBold #code #codeBold) includes: (op at: 5)) and: [((op at: 6) isInteger and: [(op at: 6) between: 4 and: 256]) and: [rgb value: (op at: 7)]]]]]]].
    op first == #image ifTrue: [
      ^n = 6 and: [(int value: (op at: 2)) and: [(int value: (op at: 3)) and: [((op at: 4) isInteger and: [(op at: 4) between: 1 and: 256]) and: [
        ((op at: 5) isInteger and: [(op at: 5) between: 1 and: 256]) and: [self isValid: #image data: {(op at: 6) at: 1. (op at: 6) at: 2. (op at: 6) at: 3. #fill}]]]]]].
    ^false
  ]
  theme [ ^theme ]
  form: aForm [ form := aForm ]
  "rectangle de cellules -> pixels"
  pixels: r [ ^Rect x: r x * cellW y: r y * cellH width: r width * cellW height: r height * cellH ]
  "dessine la décoration sur la Form, coupée à son clip ; paper : fond de sa première cellule"
  draw: deco paper: paper [ ^self draw: deco clip: (self pixels: (deco at: 3)) paper: paper ]
  "… coupée à pixelClip (en pixels : une part de son clip, la partie à repeindre)"
  draw: deco clip: pixelClip paper: paper [
    | r img |
    r := self footprint: deco first data: (deco at: 4) in: (self pixels: (deco at: 2)).
    img := self imageOf: deco first width: r width height: r height data: (deco at: 4) paper: paper.
    (PixelCanvas basicNew setForm: form x: r x y: r y clip: ((pixelClip intersect: form bounds) intersect: r)) draw: img atX: 0 y: 0
  ]
  "pixels que la décoration couvre dans son rectangle r (pixels) : tout, sauf pour un calque (filet
   d'un pixel sur un bord, ombre portée décalée de --drop)"
  footprint: kind data: d in: r [
    | t drop |
    kind == #wedge ifTrue: [
      t := theme px: 1.
      d first == #left ifTrue: [^Rect x: r x y: r y width: t height: r height].
      d first == #right ifTrue: [^Rect x: r right - t y: r y width: t height: r height].
      d first == #top ifTrue: [^Rect x: r x y: r y width: r width height: t].
      ^Rect x: r x y: r bottom - t width: r width height: t].
    kind == #squiggle ifTrue: [t := theme px: 3. ^Rect x: r x y: r bottom - t - 1 width: r width height: t].
    kind == #peercaret ifTrue: [t := theme px: 2. ^Rect x: r x y: r y width: t height: r height].
    kind == #shadow ifTrue: [
      drop := theme metric: #drop.
      d first == #right ifTrue: [^Rect x: r x y: r y + drop width: drop height: (r height - drop max: 0)].
      ^Rect x: r x + drop y: r y width: (r width - drop max: 0) height: drop].
    ^r
  ]
  "l'image d'une décoration, dessinée une fois pour un genre, une taille, des données, un fond et un
   thème : la redessiner n'est plus qu'une copie (cache #decorations, 128 images)"
  imageOf: kind width: w height: h data: d paper: paper [
    ^Color caches at: {theme. kind. w. h. d. paper} in: #decorations ifAbsentPut: [ | f |
      f := Form width: (w max: 1) height: (h max: 1) color: paper.
      self render: kind data: d on: (PixelCanvas on: f) width: w height: h paper: paper.
      f]
  ]
  render: kind data: d on: c width: w height: h paper: paper [
    kind == #deskicon ifTrue: [^self deskIcon: c width: w height: h icon: d first label: (d at: 2) selected: (d at: 3)].
    kind == #scroll ifTrue: [^self scroll: c width: w height: h position: d first size: (d at: 2)].
    kind == #menu ifTrue: [
      d size = 6 ifTrue: [^self menu: c width: w height: h rows: d first top: (d at: 2) more: (d at: 3) style: (d at: 4) title: (d at: 5) pitch: (d at: 6)].
      d size = 5 ifTrue: [^self menu: c width: w height: h rows: d first top: (d at: 2) more: (d at: 3) style: (d at: 4) title: (d at: 5)].
      ^self menu: c width: w height: h rows: d first top: (d at: 2) more: (d at: 3)].
    kind == #wtitle ifTrue: [^self windowTitle: c width: w height: h title: d first active: (d at: 2) zoom: (d at: 3)].
    kind == #wframe ifTrue: [^self windowFrame: c width: w height: h part: d first active: (d at: 2)].
    kind == #wedge ifTrue: [^c fill: (Rect x: 0 y: 0 width: w height: h) color: (theme color: #ink)].
    kind == #shadow ifTrue: [^c fill: (Rect x: 0 y: 0 width: w height: h) color: (theme isMono ifTrue: [0] ifFalse: [Color mix: paper with: 0 alpha: 140])].
    kind == #menubar ifTrue: [^self menuBar: c width: w height: h segments: d first right: (d at: 2)].
    kind == #tab ifTrue: [^self tab: c width: w height: h label: d first on: (d at: 2)].
    kind == #squiggle ifTrue: [^self squiggle: c width: w height: h].
    kind == #image ifTrue: [^self image: c width: w height: h data: d].
    kind == #pixels ifTrue: [^self pixelZone: c width: w height: h data: d paper: paper].
    kind == #peercaret ifTrue: [^c fill: (Rect x: 0 y: 0 width: w height: h) color: ((theme cellColors: (Attr fg: -1 bg: (#(#red #green #yellow #blue #magenta #cyan) indexOf: d first))) at: 2)].
    kind == #dock ifTrue: [^self dockTile: c width: w height: h icon: d first state: (d at: 2) title: (d at: 3) badge: (d at: 4)].
    kind == #button ifTrue: [^self button: c width: w height: h label: d first state: (d at: 2) kind: (d at: 3)].
    kind == #check ifTrue: [^self check: c width: w height: h on: d first state: (d at: 2) paper: paper].
    kind == #switch ifTrue: [^self switch: c width: w height: h on: d first state: (d at: 2) paper: paper].
    kind == #radio ifTrue: [^self radio: c width: w height: h on: d first state: (d at: 2) paper: paper].
    kind == #progress ifTrue: [^self progress: c width: w height: h fraction: d first phase: (d at: 2)].
    kind == #toolbutton ifTrue: [^self toolButton: c width: w height: h label: d first icon: (d at: 2) state: (d at: 3) down: (d at: 4)].
    kind == #slider ifTrue: [^self slider: c width: w height: h fraction: d first state: (d at: 2) orientation: (d at: 3) paper: paper].
    kind == #chart ifTrue: [^self chart: c width: w height: h kind: d first values: (d at: 2)].
    kind == #slidetext ifTrue: [^self slideText: c width: w height: h text: d first role: (d at: 2) align: (d at: 3) paper: paper].
    kind == #eventblock ifTrue: [^self eventBlock: c width: w height: h title: d first time: (d at: 2) color: (d at: 3) selected: (d at: 4) paper: paper]
  ]
  "bloc d'un événement : teinte claire de la couleur du calendrier, barre pleine à gauche, cadre
   d'encre quand il est choisi ; titre en gras, heure dessous si la place le permet"
  eventBlock: c width: w height: h title: title time: time color: sym selected: sel paper: paper [
    | col tint f fb y r |
    col := (theme cellColors: (Attr fg: -1 bg: (#(#red #green #yellow #blue #magenta #cyan) indexOf: sym))) at: 2.
    tint := Color mix: paper with: col alpha: 70.
    r := Rect x: 1 y: 1 width: (w - 2 max: 1) height: (h - 2 max: 1).
    c fill: r color: tint.
    c fill: (Rect x: r x y: r y width: 3 height: r height) color: col.
    sel ifTrue: [c frame: r color: (theme color: #ink) width: 2].
    fb := theme font: #sansBold.
    f := theme font: #sans.
    y := r y + 2.
    fb draw: (fb fit: title width: r width - 8) on: c atX: r x + 6 y: y ink: (theme color: #text) paper: tint.
    y := y + fb height + 1.
    y + f height <= r bottom ifTrue: [f draw: (f fit: time width: r width - 8) on: c atX: r x + 6 y: y ink: (theme color: #textDim) paper: tint]
  ]
  "gros texte d'une présentation : la police du rôle à la hauteur du rectangle (un peu moins), puis
   réduite si le texte est trop large ; encre du texte, sur le fond de la cellule"
  slideText: c width: w height: h text: aString role: role align: align paper: paper [
    | px f tw x |
    (w < 4 or: [h < 4]) ifTrue: [^self].
    px := (h * 3 // 4) max: 6.
    f := Fonts named: role size: px.
    tw := f widthOf: aString.
    tw > w ifTrue: [
      px := (px * w // (tw max: 1)) max: 6.
      f := Fonts named: role size: px.
      tw := f widthOf: aString].
    x := align == #center ifTrue: [(w - tw) // 2 max: 0] ifFalse: [0].
    f draw: aString on: c atX: x y: (h - f height) // 2 ink: (theme color: #text) paper: paper
  ]
  "graphique : barres (couleur de la sélection, cernées d'encre) ou ligne, sur une ligne de base ;
   valeurs de 0 à 1000 (hauteur pleine)"
  "image mise à l'échelle (point le plus proche), par segments d'une même couleur"
  image: c width: w height: h data: d [
    | iw ih bytes place |
    iw := d first. ih := d at: 2. bytes := d at: 3.
    place := ImageView placeWidth: iw height: ih in: w by: h mode: (d at: 4).
    0 to: (place height min: h - place y) - 1 do: [:y | | sy run start |
      sy := y * ih quo: (place height max: 1).
      run := nil. start := 0.
      0 to: place width do: [:x | | col sx o |
        x < place width
          ifTrue: [sx := x * iw quo: (place width max: 1). o := (sy * iw + sx) * 3.
            col := ((bytes at: o + 1) bitShift: 16) + ((bytes at: o + 2) bitShift: 8) + (bytes at: o + 3)]
          ifFalse: [col := nil].
        col = run ifFalse: [
          run isNil ifFalse: [c fill: (Rect x: place x + start y: place y + y width: x - start height: 1) color: run].
          run := col. start := x]]]
  ]
  "gros texte d'une diapositive en une opération de zone en pixels (comme slideText:…, calculé par
   la vue)"
  PixelLook class >> slideTextOp: aString role: role align: align width: w height: h ink: ink [
    | px f tw |
    px := (h * 3 quo: 4) max: 6.
    f := Fonts named: role size: px.
    tw := f widthOf: aString.
    tw > w ifTrue: [
      px := (px * w quo: (tw max: 1)) max: 6.
      f := Fonts named: role size: px.
      tw := f widthOf: aString].
    ^{#text. align == #center ifTrue: [(w - tw) quo: 2] ifFalse: [0]. (h - f height) quo: 2. aString. role. px. ink}
  ]
  "zone en pixels : le programme rejoué à l'échelle du rectangle (1:1 quand la vue a été dessinée à
   la taille de l'écran)"
  pixelZone: c width: w height: h data: d paper: paper [
    | lw lh sx sy |
    lw := d first. lh := d at: 2.
    sx := [:v | v * w quo: lw]. sy := [:v | v * h quo: lh].
    (d at: 3) do: [:op | | r |
      (op first == #fill or: [op first == #frame or: [op first == #image]]) ifTrue: [
        r := Rect x: (sx value: (op at: 2)) y: (sy value: (op at: 3))
          width: ((sx value: (op at: 2) + (op at: 4)) - (sx value: (op at: 2)) max: 1) height: ((sy value: (op at: 3) + (op at: 5)) - (sy value: (op at: 3)) max: 1)].
      op first == #fill ifTrue: [c fill: r color: (op at: 6)].
      op first == #frame ifTrue: [c frame: r color: (op at: 6) width: (op at: 7)].
      op first == #image ifTrue: [self image: (c sub: r) width: r width height: r height data: {(op at: 6) at: 1. (op at: 6) at: 2. (op at: 6) at: 3. #fill}].
      op first == #text ifTrue: [
        (Fonts named: (op at: 5) size: ((sy value: (op at: 6)) max: 4)) draw: (op at: 4) on: c atX: (sx value: (op at: 2)) y: (sy value: (op at: 3)) ink: (op at: 7)
          paper: (op size = 8 ifTrue: [op at: 8] ifFalse: [paper])]]
  ]
  chart: c width: w height: h kind: kind values: vs [
    | n bw gap base top ink bar prev |
    n := vs size.
    ink := theme color: #ink.
    bar := theme color: #sel.
    base := h - 1.
    top := 1.
    c hline: 0 y: base width: w color: ink.
    n = 0 ifTrue: [^self].
    bw := w // n max: 1.
    gap := bw > 3 ifTrue: [1] ifFalse: [0].
    vs doWithIndex: [:v :i | | x y hh |
      x := (i - 1) * w // n.
      hh := v * (base - top) // 1000.
      y := base - hh.
      kind == #bars
        ifTrue: [
          hh > 0 ifTrue: [
            c fill: (Rect x: x y: y width: bw - gap height: hh) color: bar.
            bw - gap > 2 ifTrue: [c frame: (Rect x: x y: y width: bw - gap height: hh + 1) color: ink]]]
        ifFalse: [| cx |
          cx := x + (bw // 2).
          prev isNil ifFalse: [c fill: (Rect x: (prev at: 1) y: ((prev at: 2) min: y) width: (cx - (prev at: 1) max: 1) height: 2) color: ink.
            c fill: (Rect x: cx y: ((prev at: 2) min: y) width: 2 height: ((prev at: 2) - y) abs + 2) color: ink].
          c fill: (Rect x: cx - 1 y: y - 1 width: 3 height: 3) color: bar.
          prev := {cx. y}]]
  ]
  ink: state [ ^state == #disabled ifTrue: [theme color: #textOff] ifFalse: [theme color: #text] ]
  "côté de la marque d'une case (cellule de code : un peu moins que sa hauteur)"
  markSize [ ^(cellH - 4 min: 3 * cellW - 2) max: 5 ]

  "bouton NeXT : cadre noir, face grise en relief ; bouton par défaut : second cadre ; focus : filet
   jaune dans la face ; libellé centré en Helvetica (voix de l'interface)"
  button: c width: w height: h label: label state: state kind: kind [
    | b face f text tw |
    face := theme color: #face.
    b := Rect x: 1 y: 0 width: w - 2 height: h.
    (kind == #default or: [kind == #primary]) ifTrue: [c frame: b color: (theme color: #ink). b := b insetBy: 1].
    c frame: b color: (theme color: #ink).
    b := b insetBy: 1.
    c fill: b color: face.
    c bevel: b light: (theme color: #hi) dark: (theme color: #shade).
    state == #focus ifTrue: [c frame: (b insetBy: 1) color: (theme color: #focus)].
    f := theme font: #sans.
    text := f fit: label width: b width - 6.
    tw := f widthOf: text.
    f draw: text on: c atX: (w - tw) // 2 y: (h - f height) // 2 ink: (self ink: state) paper: face
  ]
  "case du GEM : carré cerné, croix quand elle est cochée ; focus : cadre jaune autour"
  check: c width: w height: h on: on state: state paper: paper [
    | s x y tmp p |
    s := self markSize.
    x := 1. y := h - s // 2.
    state == #focus ifTrue: [c frame: (Rect x: x - 1 y: y - 1 width: s + 2 height: s + 2) color: (theme color: #focus)].
    tmp := self mark: {#check. on. state} size: s background: (state == #disabled ifTrue: [theme color: #face] ifFalse: [theme color: #paper]) build: [:f |
      (PixelCanvas on: f) frame: f bounds color: (self ink: state).
      on ifTrue: [
        p := Path new.
        p lineFromX: 2.5 y: 2.5 toX: s - 2.5 y: s - 2.5 width: 1.5.
        p lineFromX: s - 2.5 y: 2.5 toX: 2.5 y: s - 2.5 width: 1.5.
        self blend: p on: f color: (self ink: state)]].
    c draw: tmp atX: x y: y
  ]
  "interrupteur : piste cernée, curseur en relief à gauche (arrêt) ou à droite (marche, piste jaune)"
  switch: c width: w height: h on: on state: state paper: paper [
    | s track knob |
    s := self markSize.
    track := Rect x: 1 y: h - s // 2 width: w - 2 height: s.
    c frame: track color: (self ink: state).
    c fill: (track insetBy: 1) color: ((on and: [state ~~ #disabled]) ifTrue: [theme color: #focus] ifFalse: [theme color: #mid]).
    knob := Rect x: (on ifTrue: [track right - s] ifFalse: [track left]) y: track top width: s height: s.
    c frame: knob color: (self ink: state).
    c fill: (knob insetBy: 1) color: (theme color: #face).
    c bevel: (knob insetBy: 1) light: (theme color: #hi) dark: (theme color: #shade).
    state == #focus ifTrue: [c frame: (track insetBy: -1) color: (theme color: #focus)]
  ]
  "radio en losange : losange cerné, losange plein quand il est choisi"
  radio: c width: w height: h on: on state: state paper: paper [
    | s tmp half |
    s := self markSize.
    half := s / 2.
    tmp := self mark: {#radio. on. state} size: s background: paper build: [:f |
      self blend: (self diamond: half inset: 0) on: f color: (self ink: state).
      self blend: (self diamond: half inset: 1.5) on: f color: (state == #disabled ifTrue: [theme color: #face] ifFalse: [theme color: #paper]).
      on ifTrue: [self blend: (self diamond: half inset: 3.5) on: f color: (self ink: state)]].
    c draw: tmp atX: 1 y: h - s // 2
  ]
  diamond: half inset: k [
    ^Path new moveTo: half y: k; lineTo: half + half - k y: half; lineTo: half y: half + half - k; lineTo: k y: half; close; yourself
  ]
  "barre de progression : piste cernée en creux, part faite en jaune ; sans total, un bloc qui avance"
  progress: c width: w height: h fraction: f phase: phase [
    | track inner done |
    track := Rect x: 0 y: h // 4 width: w height: ((h - (h // 2)) max: 4).
    c frame: track color: (theme color: #ink).
    inner := track insetBy: 1.
    c fill: inner color: (theme color: #light).
    c bevel: inner light: (theme color: #shade) dark: (theme color: #hi).
    f isNil
      ifTrue: [ | bw x |
        bw := inner width // 5 max: 2.
        x := (phase * cellW) \\ (inner width max: 1).
        c fill: (Rect x: inner left + x y: inner top width: (bw min: inner right - inner left - x) height: inner height) color: (theme color: #focus)]
      ifFalse: [
        done := inner width * f // 1000.
        done > 0 ifTrue: [
          c fill: (inner withWidth: done) color: (theme color: #focus).
          done < inner width ifTrue: [c fill: (Rect x: inner left + done y: inner top width: 1 height: inner height) color: (theme color: #ink)]]]
  ]
  "bouton d'une barre d'outils : plat sur la barre, en relief au focus, creusé quand il est enfoncé
   (bascule) ; l'icône si elle tient, sinon le libellé"
  toolButton: c width: w height: h label: label icon: icon state: state down: down [
    | b face f text tw px |
    face := theme color: #face.
    b := Rect x: 0 y: 0 width: w height: h.
    c fill: b color: face.
    (down or: [state == #focus]) ifTrue: [
      c frame: b color: (theme color: #ink).
      down
        ifTrue: [c bevel: (b insetBy: 1) light: (theme color: #shade) dark: (theme color: #hi)]
        ifFalse: [c bevel: (b insetBy: 1) light: (theme color: #hi) dark: (theme color: #shade)]].
    state == #focus ifTrue: [c frame: (b insetBy: 2) color: (theme color: #focus)].
    px := h - 4.
    (icon notNil and: [px >= 8 and: [w >= (px + 4)]]) ifTrue: [
      ^c draw: (Icons form: icon size: px palette: self iconPalette background: face) atX: (w - px) // 2 y: 2].
    f := theme font: #sans.
    text := f fit: label width: w - 4.
    tw := f widthOf: text.
    f draw: text on: c atX: (w - tw) // 2 y: (h - f height) // 2 ink: (self ink: state) paper: face
  ]
  "curseur à glisser : rainure creusée (comme la barre de progression), part déjà parcourue de la
   couleur du focus, bouton en relief de la taille d'une marque ; filet du focus autour de la
   rainure"
  slider: c width: w height: h fraction: f state: state orientation: o paper: paper [
    | s groove knob pos len |
    s := self markSize.
    o == #vertical
      ifTrue: [
        groove := Rect x: (w - (s quo: 2) quo: 2) y: 1 width: ((s quo: 2) max: 4) height: (h - 2 max: 2).
        len := groove height - s max: 0.
        pos := groove bottom - s - (len * f quo: 1000).
        knob := Rect x: (w - s quo: 2) y: pos width: s height: s]
      ifFalse: [
        groove := Rect x: 1 y: (h - (s quo: 2) quo: 2) width: (w - 2 max: 2) height: ((s quo: 2) max: 4).
        len := groove width - s max: 0.
        pos := groove left + (len * f quo: 1000).
        knob := Rect x: pos y: (h - s quo: 2) width: s height: s].
    c frame: groove color: (self ink: state).
    c fill: (groove insetBy: 1) color: (theme color: #light).
    c bevel: (groove insetBy: 1) light: (theme color: #shade) dark: (theme color: #hi).
    state ~~ #disabled ifTrue: [
      o == #vertical
        ifTrue: [c fill: (Rect x: groove left + 1 y: knob bottom width: groove width - 2 height: (groove bottom - 1 - knob bottom max: 0)) color: (theme color: #focus)]
        ifFalse: [c fill: (Rect x: groove left + 1 y: groove top + 1 width: (knob left - groove left - 1 max: 0) height: groove height - 2) color: (theme color: #focus)]].
    c frame: knob color: (self ink: state).
    c fill: (knob insetBy: 1) color: (theme color: #face).
    c bevel: (knob insetBy: 1) light: (theme color: #hi) dark: (theme color: #shade).
    state == #focus ifTrue: [c frame: (groove insetBy: -1) color: (theme color: #focus)]
  ]
  "--- barres de défilement, menus, fenêtres, barre des menus, Dock, icônes du bureau (étape 8)"

  "barre de défilement de NeXT : filet noir à gauche, rainure tramée, ascenseur en relief avec sa
   prise ; à partir de deux colonnes, les deux flèches groupées en bas ; position et taille de
   l'ascenseur en rangées"
  scroll: c width: w height: h position: pos size: size [
    | knob y0 y1 th ah rows ink |
    ink := theme color: #ink.
    rows := h // cellH max: 1.
    ah := w > cellW ifTrue: [theme px: 16] ifFalse: [0].
    (h - (2 * ah)) < (2 * cellH) ifTrue: [ah := 0].
    th := h - (2 * ah).
    c fill: (Rect x: 0 y: 0 width: w height: th) pattern: {theme color: #trackA. theme color: #trackB} phaseY: 1.
    y0 := pos * th // rows. y1 := (pos + size) * th // rows min: th.
    knob := Rect x: 1 y: y0 width: w - 1 height: (y1 - y0 max: 6).
    c fill: (Rect x: knob x y: knob y width: knob width height: 1) color: ink.
    c fill: (Rect x: knob x y: knob bottom - 1 width: knob width height: 1) color: ink.
    c fill: (Rect x: knob x y: knob y + 1 width: knob width height: knob height - 2) color: (theme color: #face).
    c bevel: (Rect x: knob x y: knob y + 1 width: knob width height: knob height - 2) light: (theme color: #hi) dark: (theme color: #shade).
    "prise : trois traits ombre / reflet au milieu"
    knob height > 12 ifTrue: [ | my gx gw |
      my := knob top + (knob height // 2) - 2.
      gw := theme px: 6. gx := knob left + (knob width - gw // 2).
      0 to: 4 do: [:dy | c fill: (Rect x: gx y: my + dy width: gw height: 1) color: (dy even ifTrue: [theme color: #shade] ifFalse: [theme color: #hi])]].
    ah > 0 ifTrue: [
      {th. th + ah} doWithIndex: [:y :k | | r s cx cy |
        r := Rect x: 1 y: y width: w - 1 height: ah.
        c fill: r color: (theme color: #face).
        c fill: (Rect x: 1 y: y width: w - 1 height: 1) color: ink.
        c bevel: (Rect x: 1 y: y + 1 width: w - 1 height: ah - 1) light: (theme color: #hi) dark: (theme color: #shade).
        s := theme px: 4. cx := 1 + (w - 1 // 2). cy := y + (ah // 2).
        0 to: s - 1 do: [:i | | yy |
          yy := k = 1 ifTrue: [cy - (s // 2) + i] ifFalse: [cy + (s // 2) - i].
          c fill: (Rect x: cx - i y: yy width: 2 * i + 1 height: 1) color: ink]]].
    c fill: (Rect x: 0 y: 0 width: 1 height: h) color: ink
  ]
  "menu vertical de NeXT : panneau cerné, entrées en Helvetica, raccourci à droite (« (F2) »),
   triangle des sous-menus ; rows : {libellé. genre (#item #sub #disabled). choisi?}"
  menu: c width: w height: h rows: rows top: up more: down [
    | f y0 |
    c fill: (Rect x: 0 y: 0 width: w height: h) color: (theme color: #menu).
    c frame: (Rect x: 0 y: 0 width: w height: h) color: (theme color: #ink).
    c fill: (Rect x: w - 2 y: 2 width: 1 height: h - 2) color: (theme color: #shade).
    c fill: (Rect x: 2 y: h - 2 width: w - 3 height: 1) color: (theme color: #shade).
    f := theme font: #sans.
    rows doWithIndex: [:row :k | | label kind sel ink paper r key i |
      label := row first. kind := row at: 2. sel := row at: 3.
      r := Rect x: 2 y: k * cellH width: w - 5 height: cellH.
      paper := sel ifTrue: [theme color: #menuSel] ifFalse: [theme color: #menu].
      ink := sel ifTrue: [theme color: #menuSelText] ifFalse: [kind == #disabled ifTrue: [theme color: #textOff] ifFalse: [theme color: #menuText]].
      c fill: r color: paper.
      key := nil.
      i := label indexOfSubstring: ' (' startingAt: 1.
      (i > 1 and: [label last = $)]) ifTrue: [key := label copyFrom: i + 2 to: label size - 1. label := label copyFrom: 1 to: i - 1].
      y0 := r top + (cellH - f height // 2).
      f draw: (f fit: label width: r width - 40) on: c atX: r left + 6 y: y0 ink: ink paper: paper.
      key isNil ifFalse: [f draw: key on: c atX: r right - 6 - (f widthOf: key) y: y0 ink: ink paper: paper].
      kind == #sub ifTrue: [self triangle: c x: r right - 10 y: r top + (cellH // 2) size: (cellH // 4 max: 3) color: ink]].
    up ifTrue: [self triangle: c x: w // 2 y: cellH // 2 size: (cellH // 4 max: 3) up: true color: (theme color: #menuText)].
    down ifTrue: [self triangle: c x: w // 2 y: h - (cellH // 2) size: (cellH // 4 max: 3) up: false color: (theme color: #menuText)]
  ]
  "menu des maquettes, sans rangées de bord (écran natif) : déroulant du GEM (#bar : chasse fixe,
   coche ✓ dans la marge de gauche, raccourci à droite en notation du GEM ^D ⇧^D ◆T, trait pointillé,
   ▸ des sous-menus, ombre portée de deux pixels) ou menu de NeXT (#vertical : titre noir, rangées
   en relief en grotesque, raccourci en lettre de NeXT d D)"
  menu: c width: w height: h rows: rows top: up more: down style: style title: title [
    ^self menu: c width: w height: h rows: rows top: up more: down style: style title: title pitch: cellH
  ]
  "ch : hauteur d'une rangée en pixels (celle des cellules, ou 20 pour les menus de NeXT)"
  menu: c width: w height: h rows: rows top: up more: down style: style title: title pitch: ch [
    | f fk next ink0 off y0 bw bh bevels |
    bevels := OrderedCollection new.
    next := style == #vertical.
    f := next ifTrue: [theme font: #sans] ifFalse: [theme font: #system].
    fk := theme font: #system.
    ink0 := theme color: #menuText. off := theme color: #textOff.
    "ombre portée de deux pixels, à l'encre, dans les deux styles (maquettes : box-shadow 2px 2px)"
    bw := w - 2. bh := h - 2.
    c fill: (Rect x: 0 y: 0 width: w height: h) color: (next ifTrue: [theme color: #face] ifFalse: [theme color: #menu]).
    c fill: (Rect x: w - 2 y: 2 width: 2 height: h - 2) color: (theme color: #ink).
    c fill: (Rect x: 2 y: h - 2 width: w - 2 height: 2) color: (theme color: #ink).
    c frame: (Rect x: 0 y: 0 width: bw height: bh) color: (theme color: #ink).
    y0 := 0.
    title isNil ifFalse: [ | tf |
      tf := theme font: #sansBold.
      c fill: (Rect x: 1 y: 1 width: bw - 2 height: ch - 1) color: (theme color: #ink).
      tf draw: (tf fit: title width: bw - 12) on: c atX: 6 y: ch - tf height // 2 ink: ((theme color: #text) = (theme color: #ink) ifTrue: [theme color: #hi] ifFalse: [theme color: #text]) paper: (theme color: #ink).
      y0 := ch].
    rows doWithIndex: [:row :k | | label kind sel ink paper r key check ty rc rr |
      label := row first. kind := row at: 2. sel := row at: 3.
      r := Rect x: 1 y: y0 + (k - 1 * ch) width: bw - 2 height: (ch min: bh - 1 - (y0 + (k - 1 * ch))).
      kind == #sep
        ifTrue: [
          0 to: r width - 9 by: 4 do: [:i | c fill: (Rect x: r left + 4 + i y: r top + (ch // 2) width: 2 height: 1) color: off]]
        ifFalse: [
          paper := sel
            ifTrue: [next ifTrue: [theme color: #sel] ifFalse: [theme color: #menuSel]]
            ifFalse: [next ifTrue: [theme color: #face] ifFalse: [theme color: #menu]].
          ink := sel
            ifTrue: [next ifTrue: [theme color: #selText] ifFalse: [theme color: #menuSelText]]
            ifFalse: [kind == #disabled ifTrue: [off] ifFalse: [ink0]].
          c fill: r color: paper.
          check := nil.
          (label startsWith: '✓ ') ifTrue: [check := true. label := label copyFrom: 3 to: label size].
          (check isNil and: [label startsWith: '  ']) ifTrue: [check := false. label := label copyFrom: 3 to: label size].
          label := label trimSeparators.
          key := PopupMenu shortcutOf: label.
          key isNil ifFalse: [label := PopupMenu labelWithoutShortcut: label].
          key := next
            ifTrue: [(PopupMenu nextLetterOf: key) ifNil: [key]]
            ifFalse: [PopupMenu gemShortcutOf: key].
          "le texte découpé à sa rangée : la ligne en cache d'un libellé déborde de sa boîte"
          rc := c sub: r. rr := Rect x: 0 y: 0 width: r width height: r height.
          "NeXT : la ligne de base à 5 px du bas de la rangée (sous le filet et le relief du haut)"
          ty := next ifTrue: [rr top + ch - 5 - f ascent] ifFalse: [rr top + (ch - f height // 2)].
          f draw: (f fit: label width: rr width - (next ifTrue: [30] ifFalse: [56])) on: rc atX: rr left + (next ifTrue: [6] ifFalse: [19]) y: ty ink: ink paper: paper.
          check == true ifTrue: [f draw: '✓' on: rc atX: rr left + 5 y: ty ink: ink paper: paper].
          (key notNil and: [kind ~~ #sub]) ifTrue: [ | kf kink |
            kf := next ifTrue: [fk] ifFalse: [f].
            kink := (next and: [sel not]) ifTrue: [theme color: #textDim] ifFalse: [ink].
            self drawKey: key font: kf on: rc right: rr right - 9 top: rr top height: ch ink: kink paper: paper].
          kind == #sub ifTrue: [self triangle: rc x: rr right - 11 y: rr top + (ch // 2) size: (ch // (next ifTrue: [6] ifFalse: [5]) max: 2) color: ink].
          next ifTrue: [bevels add: {r. sel}]]].
    "NeXT : chaque rangée en relief sous un filet d'encre (clair en haut et à gauche, moyen en bas et
     à droite) ; la rangée choisie garde le filet, sans relief. Après tous les textes : la ligne en
     cache d'un libellé déborde de sa boîte, sur la rangée voisine"
    bevels do: [:b | | r |
      r := b first.
      c fill: (Rect x: r left y: r top width: r width height: 1) color: (theme color: #ink).
      (b at: 2) ifFalse: [
        c fill: (Rect x: r left y: r top + 1 width: r width height: 1) color: (theme color: #hi).
        c fill: (Rect x: r left y: r top + 1 width: 1 height: r height - 1) color: (theme color: #hi).
        c fill: (Rect x: r left + 1 y: r bottom - 1 width: r width - 1 height: 1) color: (theme color: #mid).
        c fill: (Rect x: r right - 1 y: r top + 1 width: 1 height: r height - 1) color: (theme color: #mid)]].
    up ifTrue: [self triangle: c x: w // 2 y: y0 + (ch // 2) size: (ch // 4 max: 3) up: true color: ink0].
    down ifTrue: [self triangle: c x: w // 2 y: bh - (ch // 2) size: (ch // 4 max: 3) up: false color: ink0]
  ]
  "trait ondulé rouge d'une erreur (calque : posé sur le texte, sans fond)"
  squiggle: c width: w height: h [
    | ink |
    ink := theme color: #danger.
    "vague de six pixels, sur la hauteur du calque"
    0 to: w - 1 do: [:x | c fill: (Rect x: x y: (#(2 1 0 0 1 2) at: x \\ 6 + 1) * (h - 1) // 2 width: 1 height: 1) color: ink]
  ]
  "onglet de vue (navigateur des maquettes) : l'actif sur toute la hauteur, fond de la face, filet
   jaune de trois pixels en haut, titre gras ; les autres plus bas, plus clairs, titre atténué, posés
   sur le filet du bas"
  tab: c width: w height: h label: aString on: on [
    | f top ink paper ty |
    "rangée de 17 px au lieu des 24 des maquettes : une police un peu plus petite tient dans l'onglet"
    f := Fonts named: (on ifTrue: [#sansBold] ifFalse: [#sans]) size: (theme px: 12).
    top := on ifTrue: [0] ifFalse: [2].
    paper := on ifTrue: [theme color: #face] ifFalse: [theme color: #light].
    ink := on ifTrue: [theme color: #text] ifFalse: [theme color: #textDim].
    c fill: (Rect x: 0 y: 0 width: w height: h) color: (theme color: #face).
    c fill: (Rect x: 0 y: top width: w height: h - top) color: paper.
    "le libellé d'abord : sa ligne en cache déborde de sa boîte (accents), le cadre passe par-dessus"
    "la ligne de base à 4 px du bas : les jambages tiennent, le haut des lettres sous le filet"
    ty := h - 4 - f ascent.
    f draw: (f fit: aString width: w - 8) on: c atX: (w - (f widthOf: (f fit: aString width: w - 8))) // 2 y: ty ink: ink paper: paper.
    c fill: (Rect x: 0 y: 0 width: w height: top) color: (theme color: #face).
    c fill: (Rect x: 0 y: top width: w height: 1) color: (theme color: #ink).
    c fill: (Rect x: 0 y: top width: 1 height: h - top) color: (theme color: #ink).
    c fill: (Rect x: w - 1 y: top width: 1 height: h - top) color: (theme color: #ink).
    on
      ifTrue: [
        c fill: (Rect x: 1 y: 1 width: w - 2 height: 3) color: (theme color: #focus).
        c fill: (Rect x: 1 y: 4 width: w - 2 height: 1) color: (theme color: #ink)]
      ifFalse: [
        c fill: (Rect x: 1 y: top + 1 width: w - 2 height: 1) color: (theme color: #hi).
        c fill: (Rect x: 1 y: top + 1 width: 1 height: h - top - 2) color: (theme color: #hi).
        c fill: (Rect x: 0 y: h - 1 width: w height: 1) color: (theme color: #ink)]
  ]
  "raccourci aligné à droite ; un signe absent de la police (⇧ ◆) est pris dans une autre police
   du thème qui l'a"
  drawKey: key font: f on: c right: right top: top ink: ink paper: paper [
    ^self drawKey: key font: f on: c right: right top: top height: cellH ink: ink paper: paper
  ]
  drawKey: key font: f on: c right: right top: top height: rh ink: ink paper: paper [
    | parts x |
    parts := key codePoints asArray collect: [:cp | | g |
      g := f.
      (f hasGlyphFor: cp) ifFalse: [
        g := #(#code #sans #system) inject: f into: [:found :k | (found == f and: [(theme font: k) hasGlyphFor: cp]) ifTrue: [theme font: k] ifFalse: [found]]].
      {String fromCodePoints: {cp}. g}].
    x := right - (parts inject: 0 into: [:w :p | w + ((p at: 2) widthOf: p first)]).
    parts do: [:p | | g |
      g := p at: 2.
      g draw: p first on: c atX: x y: top + (rh - g height // 2) ink: ink paper: paper.
      x := x + (g widthOf: p first)]
  ]
  "triangle plein pointé vers la droite (sous-menu), ou vers le haut / le bas (défilement)"
  triangle: c x: x y: y size: s color: ink [
    0 to: s do: [:i | c fill: (Rect x: x + i y: y - s + i width: 1 height: (s - i) * 2 + 1) color: ink]
  ]
  triangle: c x: x y: y size: s up: up color: ink [
    0 to: s do: [:i | c fill: (Rect x: x - s + i y: (up ifTrue: [y - (s // 2) + (s - i)] ifFalse: [y + (s // 2) - (s - i)]) width: (s - i) * 2 + 1 height: 1) color: ink]
  ]
  "onglet de titre de BeOS (aussi large que son titre, posé sur le cadre) : jaune et rayé du GEM
   avec ses cases pour la fenêtre active (fermeture à gauche, plein écran à droite), gris, sans
   rayures ni cases et le titre maigre pour une fenêtre inactive"
  windowTitle: c width: w height: h title: title active: active zoom: zoom [
    | f t tw face ink box x0 x1 tx sx |
    ink := theme color: #ink.
    face := active ifTrue: [theme color: #focus] ifFalse: [theme color: #tabOff].
    c fill: (Rect x: 0 y: 0 width: w height: h) color: face.
    c fill: (Rect x: 0 y: 0 width: w height: 1) color: ink.
    c fill: (Rect x: 0 y: 0 width: 1 height: h) color: ink.
    c fill: (Rect x: w - 1 y: 0 width: 1 height: h) color: ink.
    c fill: (Rect x: 1 y: 1 width: w - 2 height: 1) color: (active ifTrue: [theme color: #focusHi] ifFalse: [theme color: #hi]).
    c fill: (Rect x: 1 y: 1 width: 1 height: h - 1) color: (active ifTrue: [theme color: #focusHi] ifFalse: [theme color: #hi]).
    c fill: (Rect x: w - 2 y: 1 width: 1 height: h - 1) color: (active ifTrue: [theme color: #focusLo] ifFalse: [theme color: #mid]).
    box := theme px: 13.
    f := theme font: (active ifTrue: [#sansBold] ifFalse: [#sans]).
    x0 := (theme px: 4) + box + (theme px: 5).
    x1 := w - (theme px: 4) - box - (theme px: 5).
    zoom ifTrue: [x1 := x1 - box - (theme px: 3)].
    t := f fit: title width: (x1 - x0 - (theme px: 10) max: 8).
    tw := f widthOf: t.
    tx := x0 + ((x1 - x0 - tw) // 2 max: 0).
    active ifTrue: [
      "rayures : un trait sur deux, de part et d'autre du titre"
      sx := h - (theme px: 11) // 2.
      sx to: sx + (theme px: 11) - 1 by: 2 do: [:y |
        c fill: (Rect x: x0 y: y width: (tx - (theme px: 5) - x0 max: 0) height: 1) color: (theme color: #stripe).
        c fill: (Rect x: tx + tw + (theme px: 5) y: y width: (x1 - (tx + tw + (theme px: 5)) max: 0) height: 1) color: (theme color: #stripe)].
      self tabBox: c x: (theme px: 4) height: h size: box kind: #close.
      zoom ifTrue: [
        self tabBox: c x: w - (theme px: 4) - box height: h size: box kind: #full.
        self tabBox: c x: w - (theme px: 4) - box - (theme px: 3) - box height: h size: box kind: #mini]].
    "le titre découpé à l'intérieur de l'onglet : sa ligne en cache déborde de sa boîte (accents,
     approche) et couperait le filet du haut"
    f draw: t on: (c sub: (Rect x: 2 y: 2 width: (w - 4 max: 0) height: (h - 2 max: 0))) atX: tx - 2 y: (h - f height // 2) - 2
      ink: (active ifTrue: [theme color: #focusText] ifFalse: [theme color: #tabOffText]) paper: face
  ]
  "case de l'onglet : carré jaune en relief cerné de noir ; fermeture : une croix ; plein écran : un
   carré dans le carré, coin marqué"
  tabBox: c x: x height: h size: s kind: kind [
    | tmp |
    tmp := self mark: {#tabBox. kind} size: s background: (theme color: #focus) build: [:f | | p fc |
      fc := PixelCanvas on: f.
      fc frame: f bounds color: (theme color: #ink).
      fc bevel: (f bounds insetBy: 1) light: (theme color: #focusHi) dark: (theme color: #focusLo).
      "réduction : un trait en bas"
      kind == #mini ifTrue: [fc fill: (Rect x: 3 y: s - 5 width: s - 6 height: 2) color: (theme color: #ink)].
      kind == #close ifTrue: [
        p := Path new.
        p lineFromX: 3.5 y: 3.5 toX: s - 3.5 y: s - 3.5 width: 1.1.
        p lineFromX: s - 3.5 y: 3.5 toX: 3.5 y: s - 3.5 width: 1.1.
        self blend: p on: f color: (theme color: #ink)].
      kind == #full ifTrue: [
        fc frame: (Rect x: 3 y: 3 width: s - 6 height: s - 6) color: (theme color: #ink).
        fc frame: (Rect x: 3 y: 3 width: (s - 6) * 2 // 3 height: (s - 6) * 2 // 3) color: (theme color: #ink)]].
    c draw: tmp atX: x y: h - s // 2
  ]
  "case du GEM : carré blanc cerné ; fermeture : une croix ; plein écran : un carré dans le carré"
  gemBox: c x: x width: cw height: h kind: kind [
    | s r tmp |
    s := (h - 6 min: cw + 4) max: 7.
    r := Rect x: x + (cw - s // 2) y: h - s // 2 width: s height: s.
    tmp := self mark: {#gemBox. kind} size: s background: (theme color: #paper) build: [:f |
      (PixelCanvas on: f) frame: f bounds color: (theme color: #ink).
      kind == #close
        ifTrue: [ | p |
          p := Path new.
          p lineFromX: 2.5 y: 2.5 toX: s - 2.5 y: s - 2.5 width: 1.2.
          p lineFromX: s - 2.5 y: 2.5 toX: 2.5 y: s - 2.5 width: 1.2.
          self blend: p on: f color: (theme color: #ink)]
        ifFalse: [(PixelCanvas on: f) frame: (Rect x: 2 y: 2 width: (s - 6 max: 2) height: (s - 6 max: 2)) color: (theme color: #ink)]].
    c draw: tmp atX: r left y: r top
  ]
  "bas : barre de redimensionnement de NeXT (trois parties, les coins à part), cernée de noir ; les
   côtés (fenêtres d'avant les filets #wedge) : un filet noir"
  windowFrame: c width: w height: h part: part active: active [
    | ink corner |
    ink := theme color: #ink.
    part == #left ifTrue: [^c fill: (Rect x: 0 y: 0 width: 1 height: h) color: ink].
    part == #right ifTrue: [^c fill: (Rect x: w - 1 y: 0 width: 1 height: h) color: ink].
    c fill: (Rect x: 0 y: 0 width: w height: h) color: (theme color: #face).
    c frame: (Rect x: 0 y: 0 width: w height: h) color: ink.
    corner := theme px: 24.
    {Rect x: 1 y: 1 width: corner height: h - 2. Rect x: corner + 2 y: 1 width: (w - (2 * corner) - 4 max: 1) height: h - 2.
     Rect x: w - corner - 1 y: 1 width: corner height: h - 2} do: [:r |
      c bevel: r light: (theme color: #hi) dark: (theme color: #mid)].
    {corner + 1. w - corner - 2} do: [:x | c fill: (Rect x: x y: 1 width: 1 height: h - 2) color: ink]
  ]
  "barre des menus du GEM : blanche, filet noir ; segments {x. largeur. genre. texte. choisi?} : logo,
   application en grotesque grasse, menus en chasse fixe grasse (titre ouvert inversé) ; à droite la
   zone d'état ({texte} ou {texte. jauge ‰. texte}), séparée par des filets, en chasse fixe"
  menuBar: c width: w height: h segments: segs right: status [
    | fs fb fm paper ink x |
    paper := theme color: #menu. ink := theme color: #menuText.
    c fill: (Rect x: 0 y: 0 width: w height: h) color: paper.
    c fill: (Rect x: 0 y: h - 1 width: w height: 1) color: (theme color: #ink).
    fs := theme font: #system. fb := theme font: #sansBold. fm := theme font: #codeBold.
    segs do: [:s | | r g sel p i t |
      r := Rect x: (s at: 1) * cellW y: 0 width: (s at: 2) * cellW height: h - 1.
      sel := s at: 5.
      p := sel ifTrue: [theme color: #menuSel] ifFalse: [paper].
      i := sel ifTrue: [theme color: #menuSelText] ifFalse: [ink].
      sel ifTrue: [c fill: r color: p].
      (s at: 3) == #main
        ifTrue: [ | px |
          px := theme px: 16.
          px > (h - 2) ifTrue: [px := h - 2].
          c draw: (Icons form: #logo size: px palette: self iconPalette background: p) atX: r left + ((r width - px) // 2) y: (h - 1 - px) // 2]
        ifFalse: [(s at: 3) == #sep
          ifTrue: [c fill: (Rect x: r left + (r width // 2) y: 3 width: 1 height: h - 7) color: (theme color: #mid)]
          ifFalse: [
            g := (s at: 3) == #appName ifTrue: [fb] ifFalse: [fm].
            t := g fit: (s at: 4) trimSeparators width: r width - 4.
            g draw: t on: c atX: r left + (r width - (g widthOf: t) // 2) y: h - 1 - g height // 2 ink: i paper: p]]].
    status isString ifTrue: [status isEmpty ifFalse: [
      fs draw: status trimSeparators on: c atX: w - (fs widthOf: status trimSeparators) - 8 y: h - 1 - fs height // 2 ink: (theme color: #textDim) paper: paper]. ^self].
    x := w.
    status reverse doWithIndex: [:item :k | | iw gw y |
      gw := theme px: 40.
      iw := (fs widthOf: item first) + (item size > 1 ifTrue: [gw + (theme px: 12) + (fs widthOf: (item at: 3))] ifFalse: [0]) + (theme px: 16).
      x := x - iw.
      k > 1 ifTrue: [c fill: (Rect x: x + iw - 1 y: 0 width: 1 height: h - 1) color: (theme color: #ink)].
      y := h - 1 - fs height // 2.
      fs draw: item first on: c atX: x + (theme px: 8) y: y ink: ink paper: paper.
      item size > 1 ifTrue: [ | gx gr filled |
        gx := x + (theme px: 8) + (fs widthOf: item first) + (theme px: 6).
        gr := Rect x: gx y: h - 1 - (theme px: 8) // 2 width: gw height: (theme px: 8).
        c frame: gr color: ink.
        filled := (gw - 2) * (item at: 2) // 1000.
        0 to: filled - 1 by: 2 do: [:i | c fill: (Rect x: gr left + 1 + i y: gr top + 1 width: 1 height: gr height - 2) color: ink].
        fs draw: (item at: 3) on: c atX: gr right + (theme px: 6) y: y ink: ink paper: paper]]
  ]
  iconPalette [ ^theme isMono ifTrue: [IconPalette mono] ifFalse: [IconPalette color] ]
  "tuile du Dock de NeXT : face en relief cernée d'encre ; logo sur le gris moyen ; pastille de
   l'application qui tourne (jaune pour celle du dessus), « … » pour une application rangée qui ne
   tourne pas ; fenêtre réduite : fond du papier, son titre sur un bandeau noir ; pastille rouge"
  dockTile: c width: w height: h icon: icon state: state title: title badge: badge [
    | face px ix iy r f |
    face := state == #logo ifTrue: [theme color: #mid] ifFalse: [state == #mini ifTrue: [theme color: #paper] ifFalse: [theme color: #face]].
    r := Rect x: 0 y: 0 width: w height: h.
    c fill: r color: face.
    c frame: r color: (theme color: #ink).
    c fill: (Rect x: 1 y: 1 width: w - 2 height: 1) color: (theme color: #hi).
    c fill: (Rect x: 1 y: 1 width: 1 height: h - 2) color: (theme color: #hi).
    c fill: (Rect x: 1 y: h - 2 width: w - 2 height: 1) color: (theme color: #shade).
    c fill: (Rect x: w - 2 y: 1 width: 1 height: h - 2) color: (theme color: #shade).
    state == #logo ifFalse: [
      c fill: (Rect x: 2 y: 2 width: w - 4 height: 1) color: (theme color: #light).
      c fill: (Rect x: 2 y: 2 width: 1 height: h - 4) color: (theme color: #light)].
    px := state == #logo ifTrue: [theme px: 48] ifFalse: [theme px: 32].
    px := px min: (w - 8 min: h - 8).
    ix := (w - px) // 2.
    iy := (h - px) // 2.
    state == #mini ifTrue: [ | tf tb |
      tb := theme px: 11.
      c fill: (Rect x: 2 y: 2 width: w - 4 height: tb) color: (theme color: #ink).
      tf := Fonts named: #sansBold size: (theme px: 9).
      tf draw: (tf fit: title width: w - 8) on: c atX: (w - (tf widthOf: (tf fit: title width: w - 8))) // 2 y: 2 + (tb - tf height // 2)
        ink: (theme color: #hi) paper: (theme color: #ink).
      iy := iy + (theme px: 6)].
    c draw: (Icons form: icon size: px palette: self iconPalette background: face) atX: ix y: iy.
    (state == #run or: [state == #front]) ifTrue: [ | d |
      d := Rect x: (theme px: 4) y: h - (theme px: 4) - (theme px: 7) width: (theme px: 7) height: (theme px: 7).
      c fill: d color: (state == #front ifTrue: [theme color: #ink] ifFalse: [theme color: #hi]).
      c fill: (d insetBy: 1) color: (state == #front ifTrue: [theme color: #focus] ifFalse: [theme color: #ink])].
    state == #idle ifTrue: [
      f := theme font: #sansBold.
      f draw: '…' on: c atX: (theme px: 5) y: h - f height - 1 ink: (theme color: #ink) paper: face].
    badge isEmpty ifFalse: [ | bf br |
      bf := Fonts named: #sansBold size: (theme px: 10).
      br := Rect x: w - (theme px: 4) - ((bf widthOf: badge) + (theme px: 8) max: (theme px: 16)) y: (theme px: 4)
        width: ((bf widthOf: badge) + (theme px: 8) max: (theme px: 16)) height: (theme px: 14).
      c fill: br color: (theme color: #ink).
      c fill: (br insetBy: 1) color: (theme color: #danger).
      bf draw: badge on: c atX: br left + (br width - (bf widthOf: badge) // 2) y: br top + (br height - bf height // 2)
        ink: 16rFFFFFF paper: (theme color: #danger)]
  ]
  "icône du bureau : l'image sur le bureau (sans fond), son nom sur une étiquette ; choisie : inversée"
  deskIcon: c width: w height: h icon: name label: label selected: sel [
    | f px desk t lw pal r |
    desk := theme color: #deskA.
    c fill: (Rect x: 0 y: 0 width: w height: h) color: desk.
    px := (h - cellH - 2) max: 8.
    pal := sel ifTrue: [self iconPalette inverted] ifFalse: [self iconPalette].
    c draw: (Icons form: name size: px palette: pal background: desk) atX: (w - px) // 2 y: 1.
    f := theme font: #sans.
    t := f fit: label width: w - 4.
    lw := (f widthOf: t) + 6.
    r := Rect x: w - lw // 2 y: h - cellH + 1 width: lw height: cellH - 2.
    c fill: r color: (sel ifTrue: [theme color: #sel] ifFalse: [theme color: #deskLabel]).
    f draw: t on: c atX: r left + 3 y: r top + (r height - f height // 2)
      ink: (sel ifTrue: [theme color: #selText] ifFalse: [theme color: #deskLabelText])
      paper: (sel ifTrue: [theme color: #sel] ifFalse: [theme color: #deskLabel])
  ]

  "petite image d'une marque (croix, losange, case), rastérisée une fois par variante, taille et fond"
  mark: key size: s background: bg build: aBlock [
    ^Color caches at: {key. theme variant. s. bg} in: #looks ifAbsentPut: [ | f |
      f := Form width: s height: s color: bg.
      aBlock value: f.
      f]
  ]
  "pose un contour à l'encre sur une petite Form (bords lissés ; en 1 bit, au seuil)"
  blend: aPath on: aForm color: ink [
    | cov |
    cov := Rasterizer coverageOf: aPath width: aForm width height: aForm height.
    theme isMono ifTrue: [cov := cov thresholded].
    cov blendOn: aForm atX: 0 y: 0 color: ink
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Attr ByteArray Color Fonts Form IconPalette Icons ImageView Object OrderedCollection Path
  PixelCanvas PopupMenu Rasterizer Rect String"
