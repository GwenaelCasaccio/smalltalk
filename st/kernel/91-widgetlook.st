"Noyau : look Monolithe des composants (IHM native, étape 7). Les vues notent sur leurs cellules une
 décoration ({genre. rectangle. clip. données}, Screen>>decorate:…) ; l'écran natif peint d'abord les
 cellules, puis les décorations par-dessus, opaques, au pixel : bouton en relief de NeXT (libellé en
 Helvetica, cadre noir du bouton par défaut, filet jaune du focus), case en croix du GEM, radio en
 losange, interrupteur, barre de progression. Au terminal, rien ne change."
Object subclass: PixelLook [
  | theme form cellW cellH |
  PixelLook class >> theme: t cellWidth: w height: h [ ^self basicNew setTheme: t cellWidth: w height: h ]
  PixelLook class >> kinds [ ^#(#button #check #switch #radio #progress) ]
  setTheme: t cellWidth: w height: h [ theme := t. cellW := w. cellH := h ]
  theme [ ^theme ]
  form: aForm [ form := aForm ]
  "rectangle de cellules -> pixels"
  pixels: r [ ^Rect x: r x * cellW y: r y * cellH width: r width * cellW height: r height * cellH ]
  "dessine la décoration sur la Form, coupée à son clip ; paper : fond de sa première cellule"
  draw: deco paper: paper [
    | r c kind d |
    kind := deco first. d := deco at: 4.
    r := self pixels: (deco at: 2).
    c := PixelCanvas basicNew setForm: form x: r x y: r y clip: ((self pixels: (deco at: 3)) intersect: form bounds).
    c fill: (Rect x: 0 y: 0 width: r width height: r height) color: paper.
    kind == #button ifTrue: [^self button: c width: r width height: r height label: d first state: (d at: 2) kind: (d at: 3)].
    kind == #check ifTrue: [^self check: c width: r width height: r height on: d first state: (d at: 2) paper: paper].
    kind == #switch ifTrue: [^self switch: c width: r width height: r height on: d first state: (d at: 2) paper: paper].
    kind == #radio ifTrue: [^self radio: c width: r width height: r height on: d first state: (d at: 2) paper: paper].
    kind == #progress ifTrue: [^self progress: c width: r width height: r height fraction: d first phase: (d at: 2)]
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
    tmp := Form width: s height: s color: (state == #disabled ifTrue: [theme color: #face] ifFalse: [theme color: #paper]).
    (PixelCanvas on: tmp) frame: tmp bounds color: (self ink: state).
    on ifTrue: [
      p := Path new.
      p lineFromX: 2.5 y: 2.5 toX: s - 2.5 y: s - 2.5 width: 1.5.
      p lineFromX: s - 2.5 y: 2.5 toX: 2.5 y: s - 2.5 width: 1.5.
      self blend: p on: tmp color: (self ink: state)].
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
    tmp := Form width: s height: s color: paper.
    half := s / 2.
    self blend: (self diamond: half inset: 0) on: tmp color: (self ink: state).
    self blend: (self diamond: half inset: 1.5) on: tmp color: (state == #disabled ifTrue: [theme color: #face] ifFalse: [theme color: #paper]).
    on ifTrue: [self blend: (self diamond: half inset: 3.5) on: tmp color: (self ink: state)].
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
  "pose un contour à l'encre sur une petite Form (bords lissés ; en 1 bit, au seuil)"
  blend: aPath on: aForm color: ink [
    | cov |
    cov := Rasterizer coverageOf: aPath width: aForm width height: aForm height.
    theme isMono ifTrue: [cov := cov thresholded].
    cov blendOn: aForm atX: 0 y: 0 color: ink
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Form Object Path PixelCanvas Rasterizer Rect"
