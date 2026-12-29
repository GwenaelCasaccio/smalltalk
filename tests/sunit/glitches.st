"Écran graphique, étape 3 (#526) : chasse aux glitchs du rendu incrémental. Une suite d'opérations
 tirées au hasard d'après une graine (fenêtres ouvertes, déplacées, fermées, activées, texte tapé,
 défilé, zoom, menu) est jouée sur un bureau natif (écran simulé). Après chaque opération, l'image
 peinte pas à pas par le peintre du périphérique (dommages, bitblt des fenêtres déplacées, cache des
 rangées) doit être celle d'un peintre neuf qui peint tout l'écran. Les graines sont versionnées ici
 (GlitchTest class >> seeds) ; un échec nomme la graine, le pas et l'opération : il se rejoue en
 laissant cette seule graine."
TestCase subclass: GlitchTest [
  | device desktop random log fresh |
  GlitchTest class >> defaultTimeoutMs [ ^600000 ]
  GlitchTest class >> seeds [ ^#(1 2 3 4 5 6 7 8) ]
  GlitchTest class >> steps [ ^40 ]
  seeds [ ^self class seeds ]
  setUp [
    device := NativeCellDevice on: DisplaySession simulated settings: UiSettings new.
    device openTitle: 'glitchs' columns: 64 rows: 20.
    desktop := Desktop on: (Screen width: 64 height: 20).
    desktop device: device.
    desktop mode: #floating
  ]
  tearDown [ device close. fresh := nil. desktop := nil ]

  testIncrementalPaintEqualsFullPaint: seed [
    <data: #seeds>
    random := ReplicaRandom seed: seed.
    log := OrderedCollection new.
    desktop refresh.
    1 to: self class steps do: [:step | | op |
      op := self randomOperation.
      log add: op.
      self perform: op.
      desktop refresh.
      (DisplaySimulator checksumOf: device painter form) = self freshChecksum ifFalse: [
        ^self fail: 'glitch : graine ' , seed printString , ', pas ' , step printString , ' (' , op , ') ; opérations :' , (log inject: '' into: [:a :o | a , ' ' , o])]]
  ]

  "les recompositions partielles (une fenêtre redessinée par son application : noteRendered:, une
   fenêtre soulevée puis lâchée : ses pixels reposés) donnent l'image d'un peintre neuf, et l'écran
   d'un dessin complet du bureau"
  testPartialCompositionEqualsFullDraw: seed [
    <data: #partialSeeds>
    | ops |
    random := ReplicaRandom seed: seed.
    log := OrderedCollection new.
    desktop refresh.
    1 to: self class steps do: [:step | | op c cells decos |
      ops := desktop windows size < 3
        ifTrue: [#(#openText #openList #renderOne #liftDrop)]
        ifFalse: [#(#renderOne #renderOne #liftDrop #liftDrop #type #activate #close #move #scroll)].
      op := ops at: (self pick: ops size).
      log add: op.
      self perform: op.
      desktop refresh.
      c := DisplaySimulator checksumOf: device painter form.
      c = self freshChecksum ifFalse: [
        ^self fail: 'glitch : graine ' , seed printString , ', pas ' , step printString , ' (' , op , ') ; opérations :' , (log inject: '' into: [:a :o | a , ' ' , o]) , ' ; cellules qui diffèrent : ' , self differingCells printString].
      cells := desktop screen cells copy.
      decos := desktop screen decorations asArray.
      desktop invalidate.
      desktop refresh.
      (DisplaySimulator checksumOf: device painter form) = c ifFalse: [
        ^self fail: 'composition partielle : graine ' , seed printString , ', pas ' , step printString , ' (' , op , ') ; opérations :' , (log inject: '' into: [:a :o | a , ' ' , o]) , (self differencesFrom: cells decorations: decos)]]
  ]
  "englobant (cellules) des pixels qui diffèrent entre l'image du périphérique et celle d'un peintre neuf"
  differingCells [
    | a b w x0 y0 x1 y1 ab bb |
    a := device painter form. b := fresh form.
    ab := a bits. bb := b bits. w := a width.
    x0 := w. y0 := a height. x1 := -1. y1 := -1.
    0 to: a height - 1 do: [:y | 0 to: w - 1 do: [:x | | o |
      o := y * w + x * 4 + 1.
      ((ab at: o) = (bb at: o) and: [(ab at: o + 1) = (bb at: o + 1) and: [(ab at: o + 2) = (bb at: o + 2)]]) ifFalse: [
        x0 := x0 min: x. y0 := y0 min: y. x1 := x1 max: x. y1 := y1 max: y]]].
    x1 < 0 ifTrue: [^'aucune'].
    ^{x0 // device painter cellWidth. y0 // device painter cellHeight. x1 // device painter cellWidth. y1 // device painter cellHeight}
  ]
  "ce qui diffère entre l'écran d'avant (cellules, décorations) et celui du dessin complet"
  differencesFrom: cells decorations: decos [
    | s now |
    s := WriteStream on: String new.
    now := desktop screen decorations asArray.
    s nextPutAll: ' ; cellules :'.
    (1 to: cells size) do: [:i | (cells at: i) = (desktop screen cells at: i) ifFalse: [
      s space; print: (i - 1) \\ desktop screen width; nextPut: $,; print: (i - 1) // desktop screen width]].
    s nextPutAll: ' ; en trop :'.
    (decos reject: [:d | now includes: d]) do: [:d | s space; print: d].
    s nextPutAll: ' ; en moins :'.
    (now reject: [:d | decos includes: d]) do: [:d | s space; print: d].
    ^s contents
  ]
  partialSeeds [ ^#(11 12 13 14) ]

  "image d'un peintre neuf qui peint tout l'écran du bureau (une copie : le rendu du terminal compare
   au rendu précédent de l'écran, que le périphérique garde)"
  freshChecksum [
    | s p src |
    src := desktop screen.
    s := Screen width: src width height: src height.
    s collectDecorations.
    s blit: src x: 0 y: 0 clip: s bounds.
    s cursorX: src cursorX y: src cursorY.
    src isCursorShown ifTrue: [s showCursor] ifFalse: [s hideCursor].
    p := CellPainter theme: device theme.
    p paint: s.
    fresh := p.
    ^DisplaySimulator checksumOf: p form
  ]

  "--- opérations"
  pick: n [ ^random between: 1 and: n ]
  randomOperation [
    | ops |
    ops := desktop windows size < 3
      ifTrue: [#(#openText #openText #openList #type #move #scroll)]
      ifFalse: [#(#type #type #move #move #scroll #activate #close #zoom #menu #moveOut)].
    desktop windows isEmpty ifTrue: [ops := #(#openText #openList)].
    ^ops at: (self pick: ops size)
  ]
  openText [
    | s w |
    s := WriteStream on: String new.
    1 to: 10 + (self pick: 40) do: [:i | s nextPutAll: 'ligne ' , i printString , ' : ' , (String new: (self pick: 30) withAll: $x); nl].
    w := desktop open: (TextView new text: s contents; yourself) title: 'Texte ' , (self pick: 99) printString.
    w floatBounds: (Rect x: (self pick: 30) y: 1 + (self pick: 6) width: 18 + (self pick: 20) height: 6 + (self pick: 8)).
    desktop relayout
  ]
  openList [
    | w |
    w := desktop open: (ListView new items: ((1 to: 5 + (self pick: 30)) collect: [:i | 'élément ' , i printString]); yourself) title: 'Liste'.
    w floatBounds: (Rect x: (self pick: 30) y: 1 + (self pick: 6) width: 14 + (self pick: 16) height: 5 + (self pick: 8)).
    desktop relayout
  ]
  type [
    (self pick: 4) timesRepeat: [desktop handleKey: (#(97 98 32 13 127 101) at: (self pick: 6))]
  ]
  scroll [ desktop handleKey: (Key perform: (#(#down #up #pageDown #pageUp) at: (self pick: 4))) ]
  move [ self moveBy: (self pick: 9) - 5 dy: (self pick: 5) - 3 ]
  "une fenêtre poussée en partie hors de l'écran"
  moveOut [ self moveBy: 20 dy: 6 ]
  moveBy: dx dy: dy [
    | w before |
    w := desktop active.
    w isNil ifTrue: [^self].
    before := w bounds.
    w floatBounds: (w floatBounds moveToX: w floatBounds x + dx y: w floatBounds y + dy).
    desktop relayout.
    desktop moved: w from: before
  ]
  activate [ desktop activate: (desktop windows at: (self pick: desktop windows size)) ]
  "une fenêtre changée puis recomposée seule, comme par son application"
  renderOne [
    | w |
    desktop windows isEmpty ifTrue: [^self].
    w := desktop windows at: (self pick: desktop windows size).
    (self pick: 3) timesRepeat: [w handleKey: (#(97 98 32 13) at: (self pick: 4))].
    desktop noteRendered: {w}
  ]
  "la fenêtre active soulevée (glissé au pixel près), puis lâchée plus loin"
  liftDrop [
    | w cw ch px py |
    w := desktop active.
    (w isNil or: [(desktop canLift: w) not]) ifTrue: [^self].
    cw := device painter cellWidth. ch := device painter cellHeight.
    px := (w bounds x + 2) * cw + 1. py := w bounds y * ch + 1.
    device handle: (MouseEvent encode: 0 action: 0 x: px y: py mods: 0).
    desktop lift: w.
    desktop refresh.
    device handle: (MouseEvent encode: 0 action: 1 x: (px + ((self pick: 21) - 11 * cw) max: 0) y: (py + ((self pick: 9) - 5 * ch) max: 0) mods: 0).
    desktop dropLifted
  ]
  close [ desktop active isNil ifFalse: [desktop close: desktop active] ]
  zoom [ desktop toggleZoom ]
  "le menu de la barre ouvert puis refermé par Échap"
  menu [
    desktop handleMouse: (MouseEvent from: (MouseEvent encode: 0 action: 0 x: 2 y: 0 mods: 0)).
    desktop refresh.
    desktop handleKey: 27
  ]
]
