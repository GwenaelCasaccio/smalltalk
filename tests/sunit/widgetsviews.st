"Épique #504 : focus (étape 0), image et dessin (8), arbre à colonnes (9), barre de défilement (10),
 glisser-déposer (15), liste paresseuse à sélection multiple (16) ; st/kernel/92-wyviews.st,
 92-wzdrag.st, 92-wzfocus.st"
TestCase subclass: WidgetViewsTest [
  lines: aView width: w height: h [ | s | s := Screen width: w height: h. aView bounds: (Rect x: 0 y: 0 width: w height: h). aView drawOnScreen: s. ^s lines ]
  shift: k [ ^k + 16777216 ]
  ctrl: k [ ^k + 67108864 ]
  alt: k [ ^k + 33554432 ]

  "--- ScrollBar"
  testScrollBarThumbAndMouse [
    | b log |
    b := ScrollBar new.
    log := OrderedCollection new.
    b onScroll: [:p | log add: p].
    b bounds: (Rect x: 0 y: 0 width: 1 height: 10).
    b total: 100 visible: 10 position: 0.
    (self expect: b thumb asArray) to equal: #(0 1).
    b handleMouse: (MouseEvent button: 0 action: 0 x: 0 y: 9).
    (self expect: b position) to equal: 90.
    b handleMouse: (MouseEvent button: 4 action: 0 x: 0 y: 0).
    (self expect: log asArray) to equal: #(90 87).
    b total: 5 visible: 10 position: 3.
    (self expect: b thumb) to beNil.
    (self expect: b position) to equal: 0
  ]
  "ScrollView passe par elle : même ascenseur qu'avant"
  testScrollViewUsesTheBar [
    | sv t |
    t := Vertical new.
    1 to: 40 do: [:i | t add: (Label text: i printString) size: (Constraint fixed: 1)].
    sv := ScrollView on: t.
    sv bounds: (Rect x: 0 y: 0 width: 10 height: 10).
    (self expect: sv thumb asArray) to equal: #(0 2).
    sv scrollTo: 31.
    (self expect: sv thumb asArray) to equal: #(8 2).
    sv handleMouse: (MouseEvent button: 0 action: 0 x: 9 y: 0).
    (self expect: sv offsetY) to equal: 0
  ]

  "--- ListBox"
  testListBoxIsLazy [
    | l asked |
    asked := 0.
    l := ListBox count: [100000] item: [:i | asked := asked + 1. 'n' , i printString].
    (self expect: (self lines: l width: 12 height: 3)) to equal: #('n1         █' 'n2         │' 'n3         │').
    (self expect: asked) to equal: 3.
    l handleKey: Key end.
    (self expect: l selectedItem) to equal: 'n100000'.
    (self expect: l top) to equal: 99997.
    (self expect: asked < 10) to beTrue
  ]
  testListBoxMultipleSelection [
    | l changes |
    l := ListBox items: #(#a #b #c #d #e).
    l multiple: true.
    changes := OrderedCollection new.
    l on: #selectionChanged do: [:m | changes add: m data].
    l bounds: (Rect x: 0 y: 0 width: 10 height: 5).
    l handleKey: Key down; handleKey: (self shift: Key down); handleKey: (self shift: Key down).
    (self expect: l selectedItems) to equal: #(#b #c #d).
    l handleMouse: (MouseEvent button: 0 action: 0 x: 1 y: 0) .
    (self expect: l selectedItems) to equal: #(#a).
    l handleMouse: (MouseEvent basicNew setButton: 0 action: 0 x: 1 y: 4 mods: 4).
    (self expect: l selectedItems) to equal: #(#a #e).
    l handleMouse: (MouseEvent basicNew setButton: 0 action: 0 x: 1 y: 2 mods: 1).
    (self expect: l selectedItems) to equal: #(#c #d #e).
    l handleKey: (self ctrl: 97).
    (self expect: l selectedItems size) to equal: 5.
    (self expect: l clipboardText) to equal: 'a
b
c
d
e'.
    (self expect: changes last size) to equal: 5
  ]
  testListBoxOpenAndReload [
    | l opened data |
    data := OrderedCollection withAll: #(1 2 3).
    l := ListBox count: [data size] item: [:i | data at: i].
    opened := OrderedCollection new.
    l onOpen: [:e | opened add: e].
    l bounds: (Rect x: 0 y: 0 width: 10 height: 5).
    l handleKey: Key end; handleKey: Key enter.
    (self expect: opened asArray) to equal: #(3).
    data removeLast; removeLast.
    l reload.
    (self expect: l cursor) to equal: 1.
    (self expect: l size) to equal: 1
  ]

  "--- TreeTable"
  table [
    | tt |
    tt := TreeTable roots: #(3 10) children: [:n | n > 8 ifTrue: [{n - 1. n - 2}] ifFalse: [#()]] columns: #('Nœud' 'Carré').
    tt columns at: 2 put: ((DataColumn title: 'Carré') key: [:n | n * n]; align: #right; yourself).
    tt bounds: (Rect x: 0 y: 0 width: 24 height: 7).
    ^tt
  ]
  testTreeTableColumns [
    | tt |
    tt := self table.
    tt expandAll.
    (self expect: (self lines: tt width: 24 height: 7)) to equal: #('Nœud               Carré' '  3                    9' '▾ 10                 100' '  ▾ 9                 81' '      8               64' '      7               49' '    8                 64')
  ]
  "un clic sur l'en-tête trie (croissant puis décroissant) les enfants de chaque parent"
  testTreeTableSort [
    | tt |
    tt := self table.
    tt expandAll.
    tt handleMouse: (MouseEvent button: 0 action: 0 x: 20 y: 0).
    tt handleMouse: (MouseEvent button: 0 action: 0 x: 20 y: 0).
    (self expect: tt sortDescending) to beTrue.
    (self expect: ((tt rows collect: [:r | r first]) asArray)) to equal: #(10 9 8 7 8 3).
    tt handleKey: Key down.
    (self expect: tt selectedNode) to equal: 9
  ]

  "--- ImageView, DrawingView"
  testImageViewHalfBlocks [
    | f iv ls |
    f := Form width: 8 height: 4 color: 16rFF0000.
    f fill: (Rect x: 0 y: 2 width: 8 height: 2) color: 16r0000FF.
    iv := ImageView form: f.
    ls := self lines: iv width: 4 height: 1.
    (self expect: ls first) to equal: '▀▀▀▀'.
    (self expect: (ImageView placeWidth: 100 height: 50 in: 10 by: 10 mode: #fit)) to equal: (Rect x: 0 y: 2 width: 10 height: 5).
    (self expect: (ImageView placeWidth: 100 height: 50 in: 10 by: 10 mode: #fill)) to equal: (Rect x: -5 y: 0 width: 20 height: 10).
    (self expect: (ColorPicker quickIndexOf: 16rFF0000)) to equal: 196.
    (self expect: (ColorPicker quickIndexOf: 16r808080)) to equal: 244
  ]
  testImageViewNoFormShowsAlt [
    | iv |
    iv := ImageView new.
    iv alt: 'logo'.
    (self expect: (self lines: iv width: 8 height: 1)) to equal: #('logo')
  ]
  "décoration native : image réduite à 128 pixels au plus, données vérifiées"
  testImageDecoration [
    | f iv scr d |
    f := Form width: 300 height: 30 color: 16r00FF00.
    iv := ImageView form: f.
    iv bounds: (Rect x: 0 y: 0 width: 20 height: 4).
    scr := Screen width: 20 height: 4. scr collectDecorations.
    iv drawOn: ((Canvas on: scr) sub: iv bounds).
    d := scr decorations first at: 4.
    (self expect: (d copyFrom: 1 to: 2)) to equal: #(100 10).
    (self expect: (PixelLook isValid: #image data: d)) to beTrue.
    (self expect: (PixelLook isValid: #image data: {2. 2. ByteArray new: 5. #fit})) to beFalse.
    (self expect: (PixelLook isValid: #image data: {200. 2. ByteArray new: 1200. #fit})) to beFalse
  ]
  testDrawingViewDrawsOnceAndMapsTheMouse [
    | dv count hits |
    count := 0. hits := OrderedCollection new.
    dv := DrawingView new.
    dv drawBlock: [:c | count := count + 1. c fill: (Rect x: 0 y: 0 width: 20 height: 16) color: 0].
    dv onMouse: [:x :y :m | hits add: {x. y}].
    self lines: dv width: 10 height: 4.
    self lines: dv width: 10 height: 4.
    (self expect: count) to equal: 1.
    (self expect: dv drawingWidth) to equal: 40.
    dv handleMouse: (MouseEvent button: 0 action: 0 x: 5 y: 2).
    (self expect: hits first) to equal: #(22 20).
    dv redraw.
    self lines: dv width: 10 height: 4.
    (self expect: count) to equal: 2
  ]

  "--- glisser-déposer (fenêtre sans bureau : elle suit le glissé elle-même)"
  dragWindow: log [
    | a b row w |
    a := ListBox items: #('un' 'deux' 'trois').
    a draggable: true.
    a propertyAt: #dragLog put: log.
    b := ListBox items: #().
    b onDrop: [:objs :i | log add: {objs. i}] accepts: [:o | o isArray].
    row := Horizontal new.
    row add: a; add: b.
    w := Window on: row title: 'G'.
    w bounds: (Rect x: 0 y: 0 width: 22 height: 7).
    w layout.
    ^w
  ]
  drag: w fromX: x y: y toX: tx y: ty [
    w handleMouse: (MouseEvent button: 0 action: 0 x: x y: y).
    w handleMouse: (MouseEvent button: 0 action: 2 x: x + 3 y: y).
    w handleMouse: (MouseEvent button: 0 action: 2 x: tx y: ty).
    ^w dragSession
  ]
  testDragBetweenTwoLists [
    | log w s |
    log := OrderedCollection new.
    w := self dragWindow: log.
    s := self drag: w fromX: 2 y: 2 toX: 15 y: 1.
    (self expect: s label) to equal: '1 éléments'.
    (self expect: s target) to beIdenticalTo: (w content children at: 2).
    w handleMouse: (MouseEvent button: 0 action: 1 x: 15 y: 1).
    (self expect: w dragSession) to beNil.
    (self expect: log asArray) to equal: {{#('deux'). 1}}
  ]
  testDragCancelledByEscape [
    | log w |
    log := OrderedCollection new.
    w := self dragWindow: log.
    self drag: w fromX: 2 y: 1 toX: 15 y: 1.
    w handleKey: Key escape.
    (self expect: w dragSession) to beNil.
    w handleMouse: (MouseEvent button: 0 action: 1 x: 15 y: 1).
    (self expect: log isEmpty) to beTrue
  ]
  "un petit mouvement reste un clic ; une vue qui refuse ne reçoit rien"
  testDragNeedsDistanceAndATarget [
    | log w |
    log := OrderedCollection new.
    w := self dragWindow: log.
    w handleMouse: (MouseEvent button: 0 action: 0 x: 2 y: 1).
    w handleMouse: (MouseEvent button: 0 action: 2 x: 3 y: 1).
    (self expect: w dragSession) to beNil.
    w handleMouse: (MouseEvent button: 0 action: 1 x: 3 y: 1).
    self drag: w fromX: 2 y: 1 toX: 4 y: 3.
    w handleMouse: (MouseEvent button: 0 action: 1 x: 4 y: 3).
    (self expect: log isEmpty) to beTrue
  ]
  "vers une autre application : une donnée simple, copiée ; un objet quelconque est refusé"
  testDragTransferable [
    | s t |
    (self expect: (DragSession isTransferable: #('a' 1 #b (true nil)))) to beTrue.
    (self expect: (DragSession isTransferable: {Object new})) to beFalse.
    t := 'texte' copy.
    s := DragSession source: View new object: {t}.
    (self expect: (s objectFor: nil) first) to equal: 'texte'.
    (self expect: ((s objectFor: nil) first == t)) to beFalse.
    s := DragSession source: View new object: Object new.
    (self expect: (s objectFor: nil)) to beNil
  ]
  "un texte se dépose dans un champ modifiable"
  testDropTextIntoInput [
    | i s |
    i := Input new.
    s := DragSession source: View new object: 'abc'.
    (self expect: (i acceptsDrop: s)) to beTrue.
    i drop: s atX: 0 y: 0.
    (self expect: i text) to equal: 'abc'.
    i readOnly: true.
    (self expect: (i acceptsDrop: s)) to beFalse
  ]

  "--- focus"
  testClickFocusesTheNearestFocusableParent [
    | sv w |
    sv := ScrollView on: (Label text: 'texte').
    w := Window on: (Vertical new add: (Input new); add: sv; yourself) title: 'F'.
    w bounds: (Rect x: 0 y: 0 width: 20 height: 8).
    w layout.
    (self expect: sv child focusTarget) to beIdenticalTo: sv.
    w handleMouse: (MouseEvent button: 0 action: 0 x: 2 y: 6).
    w handleMouse: (MouseEvent button: 0 action: 1 x: 2 y: 6).
    (self expect: w focusView) to beIdenticalTo: sv
  ]
  testMnemonicsInAWindow [
    | b i w log |
    log := OrderedCollection new.
    i := Input new.
    i mnemonic: $N.
    b := Button label: 'Valider' do: [log add: #ok].
    b mnemonic: $v.
    w := Window on: (Vertical new add: i; add: b; yourself) title: 'M'.
    w bounds: (Rect x: 0 y: 0 width: 20 height: 6).
    w layout.
    w handleKey: (self alt: 118).
    (self expect: log asArray) to equal: #(#ok).
    (self expect: w focusView) to beIdenticalTo: b.
    w handleKey: (self alt: 110).
    (self expect: w focusView) to beIdenticalTo: i.
    (self expect: (w handleKey: (self alt: 122))) to beFalse
  ]
  testMnemonicIsUnderlined [
    | b s |
    b := Button label: 'Ouvrir'.
    b mnemonic: $v.
    s := Screen width: 10 height: 1.
    b bounds: (Rect x: 0 y: 0 width: 10 height: 1).
    b drawOnScreen: s.
    (self expect: ((s attrAtX: 4 y: 0) bitAnd: Attr underline) ~= 0) to beTrue.
    (self expect: ((s attrAtX: 3 y: 0) bitAnd: Attr underline) = 0) to beTrue
  ]
  testMnemonicInADialog [
    | d w a |
    w := Window on: (Label text: 'x') title: 'W'.
    w bounds: (Rect x: 0 y: 0 width: 60 height: 20).
    d := FormDialog title: 'F'.
    a := d add: #a label: 'A' field: Input new.
    a mnemonic: $a.
    d add: #b label: 'B' field: Input new.
    w openDialog: d then: [:r | ].
    d cycleFocus: 1.
    d handleKey: (self alt: 97).
    (self expect: d focusView) to beIdenticalTo: a
  ]
]
