"Noyau : look Monolithe des composants (IHM native, étape 7). Les vues notent sur leurs cellules une
 décoration ({genre. rectangle. clip. données}, Screen>>decorate:…) ; l'écran natif peint d'abord les
 cellules, puis les décorations par-dessus, opaques, au pixel : bouton en relief de NeXT (libellé en
 Helvetica, cadre noir du bouton par défaut, filet jaune du focus), case en croix du GEM, radio en
 losange, interrupteur, barre de progression. Au terminal, rien ne change."
Object subclass: PixelLook [
  | theme form cellW cellH |
  PixelLook class >> theme: t cellWidth: w height: h [ ^self basicNew setTheme: t cellWidth: w height: h ]
  PixelLook class >> kinds [ ^#(#button #check #switch #radio #progress #scroll #menu #wtitle #wframe #menubar #dock #deskicon #chart #slidetext #eventblock) ]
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
    kind == #wtitle ifTrue: [^d size = 3 and: [(str value: d first) and: [(bool value: (d at: 2)) and: [bool value: (d at: 3)]]]].
    kind == #wframe ifTrue: [^d size = 2 and: [(#(#left #right #bottom) includes: d first) and: [bool value: (d at: 2)]]].
    kind == #menu ifTrue: [
      ^d size = 3 and: [(bool value: (d at: 2)) and: [(bool value: (d at: 3)) and: [d first isArray and: [d first size <= 1000 and: [
        d first allSatisfy: [:row | row isArray and: [row size = 3 and: [(str value: row first) and: [(#(#item #sub #disabled) includes: (row at: 2)) and: [bool value: (row at: 3)]]]]]]]]]]].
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
    r := self pixels: (deco at: 2).
    img := self imageOf: deco first width: r width height: r height data: (deco at: 4) paper: paper.
    (PixelCanvas basicNew setForm: form x: r x y: r y clip: (pixelClip intersect: form bounds)) draw: img atX: 0 y: 0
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
    kind == #menu ifTrue: [^self menu: c width: w height: h rows: d first top: (d at: 2) more: (d at: 3)].
    kind == #wtitle ifTrue: [^self windowTitle: c width: w height: h title: d first active: (d at: 2) zoom: (d at: 3)].
    kind == #wframe ifTrue: [^self windowFrame: c width: w height: h part: d first active: (d at: 2)].
    kind == #menubar ifTrue: [^self menuBar: c width: w height: h segments: d first right: (d at: 2)].
    kind == #dock ifTrue: [^self dock: c width: w height: h tiles: d first message: (d at: 2)].
    kind == #button ifTrue: [^self button: c width: w height: h label: d first state: (d at: 2) kind: (d at: 3)].
    kind == #check ifTrue: [^self check: c width: w height: h on: d first state: (d at: 2) paper: paper].
    kind == #switch ifTrue: [^self switch: c width: w height: h on: d first state: (d at: 2) paper: paper].
    kind == #radio ifTrue: [^self radio: c width: w height: h on: d first state: (d at: 2) paper: paper].
    kind == #progress ifTrue: [^self progress: c width: w height: h fraction: d first phase: (d at: 2)].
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
  "--- barres de défilement, menus, fenêtres, barre des menus, Dock, icônes du bureau (étape 8)"

  "barre de défilement de NeXT : rainure tramée, ascenseur en relief avec sa prise ; position et
   taille en rangées"
  scroll: c width: w height: h position: pos size: size [
    | knob y0 y1 |
    c fill: (Rect x: 0 y: 0 width: w height: h) pattern: {theme color: #trackA. theme color: #trackB} phaseY: 1.
    c fill: (Rect x: 0 y: 0 width: 1 height: h) color: (theme color: #shade).
    c fill: (Rect x: w - 1 y: 0 width: 1 height: h) color: (theme color: #shade).
    y0 := pos * cellH. y1 := (pos + size) * cellH min: h.
    knob := Rect x: 1 y: y0 width: w - 2 height: (y1 - y0 max: 4).
    c frame: knob color: (theme color: #ink).
    c fill: (knob insetBy: 1) color: (theme color: #face).
    c bevel: (knob insetBy: 1) light: (theme color: #hi) dark: (theme color: #shade).
    "prise : trois filets au milieu"
    knob height > 12 ifTrue: [ | my |
      my := knob top + (knob height // 2).
      #(-3 0 3) do: [:dy |
        c fill: (Rect x: knob left + 3 y: my + dy width: (knob width - 6 max: 1) height: 1) color: (theme color: #shade).
        c fill: (Rect x: knob left + 3 y: my + dy + 1 width: (knob width - 6 max: 1) height: 1) color: (theme color: #hi)]]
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
  "triangle plein pointé vers la droite (sous-menu), ou vers le haut / le bas (défilement)"
  triangle: c x: x y: y size: s color: ink [
    0 to: s do: [:i | c fill: (Rect x: x + i y: y - s + i width: 1 height: (s - i) * 2 + 1) color: ink]
  ]
  triangle: c x: x y: y size: s up: up color: ink [
    0 to: s do: [:i | c fill: (Rect x: x - s + i y: (up ifTrue: [y - (s // 2) + (s - i)] ifFalse: [y + (s // 2) - (s - i)]) width: (s - i) * 2 + 1 height: 1) color: ink]
  ]
  "barre de titre : rayures de la fenêtre active, onglet jaune de BeOS qui porte le titre (gris
   quand elle est inactive), cases du GEM : plein écran (avant-dernière) et fermeture"
  windowTitle: c width: w height: h title: title active: active zoom: zoom [
    | f t tw tab face ink |
    face := theme color: #face. ink := theme color: #ink.
    c fill: (Rect x: 0 y: 0 width: w height: h) color: face.
    c frame: (Rect x: 0 y: 0 width: w height: h) color: ink.
    c fill: (Rect x: 1 y: 1 width: w - 2 height: 1) color: (theme color: #hi).
    active ifTrue: [
      4 to: h - 4 by: 2 do: [:y | c fill: (Rect x: 3 y: y width: w - 6 height: 1) color: (theme color: #stripe)]].
    f := theme font: #sansBold.
    t := f fit: title width: w - (8 * cellW).
    tw := (f widthOf: t) + 16.
    tab := Rect x: cellW y: 0 width: tw height: h.
    c fill: tab color: (active ifTrue: [theme color: #focus] ifFalse: [theme color: #tabOff]).
    c frame: tab color: ink.
    c fill: (Rect x: tab left + 1 y: 1 width: tab width - 2 height: 1) color: (active ifTrue: [theme color: #focusHi] ifFalse: [theme color: #hi]).
    f draw: t on: c atX: tab left + 8 y: h - f height // 2
      ink: (active ifTrue: [theme color: #focusText] ifFalse: [theme color: #tabOffText])
      paper: (active ifTrue: [theme color: #focus] ifFalse: [theme color: #tabOff]).
    self gemBox: c x: w - (3 * cellW) width: cellW height: h kind: #close.
    zoom ifTrue: [self gemBox: c x: w - (5 * cellW) width: cellW height: h kind: #full]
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
  "bords : côtés gris cernés de noir ; bas : barre de redimensionnement de NeXT, coupée près des coins"
  windowFrame: c width: w height: h part: part active: active [
    | ink |
    ink := theme color: #ink.
    part == #left ifTrue: [
      c fill: (Rect x: 0 y: 0 width: 1 height: h) color: ink.
      c fill: (Rect x: 1 y: 0 width: 1 height: h) color: (theme color: #hi).
      c fill: (Rect x: w - 1 y: 0 width: 1 height: h) color: ink].
    part == #right ifTrue: [
      c fill: (Rect x: 0 y: 0 width: 1 height: h) color: ink.
      c fill: (Rect x: w - 2 y: 0 width: 1 height: h) color: (theme color: #shade).
      c fill: (Rect x: w - 1 y: 0 width: 1 height: h) color: ink].
    part == #bottom ifTrue: [
      c frame: (Rect x: 0 y: 0 width: w height: h) color: ink.
      c bevel: (Rect x: 1 y: 1 width: w - 2 height: h - 2) light: (theme color: #hi) dark: (theme color: #shade).
      {3 * cellW. w - (3 * cellW)} do: [:x |
        c fill: (Rect x: x y: 1 width: 1 height: h - 2) color: ink.
        c fill: (Rect x: x + 1 y: 1 width: 1 height: h - 2) color: (theme color: #hi)]]
  ]
  "barre des menus du GEM : blanche, filet noir ; segments {x. largeur. genre. texte. choisi?} ;
   à droite, le coin d'état"
  menuBar: c width: w height: h segments: segs right: rightText [
    | f fb paper ink |
    paper := theme color: #menu. ink := theme color: #menuText.
    c fill: (Rect x: 0 y: 0 width: w height: h) color: paper.
    c fill: (Rect x: 0 y: h - 1 width: w height: 1) color: (theme color: #ink).
    f := theme font: #sans. fb := theme font: #sansBold.
    segs do: [:s | | r g sel p i t |
      r := Rect x: (s at: 1) * cellW y: 0 width: (s at: 2) * cellW height: h - 1.
      sel := s at: 5.
      p := sel ifTrue: [theme color: #menuSel] ifFalse: [paper].
      i := sel ifTrue: [theme color: #menuSelText] ifFalse: [ink].
      sel ifTrue: [c fill: r color: p].
      (s at: 3) == #main
        ifTrue: [ | px |
          px := h - 4 max: 8.
          c draw: (Icons form: #logo size: px palette: self iconPalette background: p) atX: r left + ((r width - px) // 2) y: 2]
        ifFalse: [(s at: 3) == #sep
          ifTrue: [c fill: (Rect x: r left + (r width // 2) y: 3 width: 1 height: h - 7) color: (theme color: #mid)]
          ifFalse: [
            g := (s at: 3) == #appName ifTrue: [fb] ifFalse: [f].
            t := g fit: (s at: 4) trimSeparators width: r width - 4.
            g draw: t on: c atX: r left + (r width - (g widthOf: t) // 2) y: h - 1 - g height // 2 ink: i paper: p]]].
    rightText isEmpty ifFalse: [ | t |
      t := rightText trimSeparators.
      f draw: t on: c atX: w - (f widthOf: t) - 8 y: h - 1 - f height // 2 ink: (theme color: #textDim) paper: paper]
  ]
  iconPalette [ ^theme isMono ifTrue: [IconPalette mono] ifFalse: [IconPalette color] ]
  "Dock : tuiles {x. largeur. icône. libellé. active?} en relief, message à droite"
  dock: c width: w height: h tiles: tiles message: msg [
    | f px |
    c fill: (Rect x: 0 y: 0 width: w height: h) color: (theme color: #face).
    c fill: (Rect x: 0 y: 0 width: w height: 1) color: (theme color: #ink).
    c fill: (Rect x: 0 y: 1 width: w height: 1) color: (theme color: #hi).
    f := theme font: #sans.
    px := h - 4 max: 8.
    tiles do: [:t | | r face txt |
      r := Rect x: (t at: 1) * cellW + 1 y: 2 width: (t at: 2) * cellW - 2 height: h - 3.
      face := (t at: 5) ifTrue: [theme color: #focus] ifFalse: [theme color: #face].
      c fill: r color: face.
      c frame: r color: (theme color: #ink).
      c bevel: (r insetBy: 1) light: ((t at: 5) ifTrue: [theme color: #focusHi] ifFalse: [theme color: #hi]) dark: ((t at: 5) ifTrue: [theme color: #focusLo] ifFalse: [theme color: #shade]).
      c draw: (Icons form: (t at: 3) size: px - 2 palette: self iconPalette background: face) atX: r left + 3 y: r top + 1.
      txt := f fit: (t at: 4) width: r width - px - 8.
      f draw: txt on: c atX: r left + px + 4 y: r top + (r height - f height // 2) ink: (theme color: #text) paper: face].
    msg isEmpty ifFalse: [ | t x |
      x := tiles isEmpty ifTrue: [8] ifFalse: [(tiles last at: 1) + (tiles last at: 2) * cellW + 12].
      t := f fit: msg trimSeparators width: w - x - 8.
      f draw: t on: c atX: x y: 2 + (h - 2 - f height // 2) ink: (theme color: #text) paper: (theme color: #face)]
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
"requires: Array Attr Color Fonts Form IconPalette Icons Object OrderedCollection Path PixelCanvas Rasterizer
  Rect"
