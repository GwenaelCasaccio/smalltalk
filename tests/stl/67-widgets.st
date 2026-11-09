Eval [
  | s l t m sp got menu input acc down up enter |
  down := Key down. up := Key up. enter := Key enter.

  "--- Label, StatusBar"
  s := Screen width: 20 height: 3.
  l := Label text: 'Bonjour'.
  l x: 0 y: 0 width: 20 height: 1; align: #center.
  l drawOnScreen: s.
  (StatusBar new left: 'gauche'; right: 'droite'; x: 0 y: 2 width: 20 height: 1; yourself) drawOnScreen: s.
  Transcript showCr: s text.
  (Attr describe: (s attrAtX: 0 y: 2)) printNl.

  "--- ListView : sélection, défilement, recherche, ouverture"
  l := ListView new.
  l x: 0 y: 0 width: 10 height: 3.
  got := OrderedCollection new.
  l onSelect: [:e | got add: e]; onOpen: [:e | got add: 'open ', e].
  l items: #('alpha' 'beta' 'gamma' 'delta' 'epsilon').
  l selection printNl.
  l handleKey: down; handleKey: down; handleKey: down; handleKey: down.
  l selection printNl.
  l top printNl.
  l focused: true.
  s := Screen width: 10 height: 3.
  l drawOnScreen: s.
  Transcript showCr: s text.
  (Attr describe: (s attrAtX: 0 y: 2)) printNl.
  l handleKey: Key home.
  l top printNl.
  l handleKey: $e value.
  l selectedItem printNl.
  l handleKey: $e value.
  l selectedItem printNl.
  l handleKey: enter.
  l handleKey: Key end; handleKey: up.
  got asArray printNl.
  "souris : clic = sélection, clic sur la sélection = ouverture, molette"
  got := OrderedCollection new.
  l handleMouse: (MouseEvent button: 0 action: 0 x: 2 y: 0).
  l handleMouse: (MouseEvent button: 0 action: 0 x: 2 y: 0).
  l handleMouse: (MouseEvent button: 5 action: 0 x: 0 y: 0).
  got asArray printNl.
  l top printNl.
  (l handleKey: (Key withCtrl: 120)) printNl.
  "items: garde la sélection dans les bornes"
  l items: #('x' 'y').
  l selection printNl.
  l items: #().
  l selectedItem printNl.
  (l handleKey: down) printNl.

  "--- TextView : édition"
  t := TextView new.
  t x: 0 y: 0 width: 12 height: 3.
  t text: 'ab'.
  t handleKey: Key end.
  #(99 100) do: [:c | t handleKey: c].
  t text printNl.
  t handleKey: enter.
  (Utf8 decode: 'été') do: [:c | t handleKey: c].
  t handleKey: 8364.
  t text printNl.
  t row printNl.
  t col printNl.
  t cursorColumn printNl.
  t handleKey: Key left.
  t handleKey: Key backspace.
  t text printNl.
  t handleKey: Key home; handleKey: Key backspace.
  t text printNl.
  t handleKey: Key delete.
  t text printNl.
  "lignes et déplacement vertical (colonne visée conservée)"
  t text: 'longue ligne
x
autre ligne'.
  t handleKey: Key end.
  t handleKey: down; handleKey: down.
  (t row -> t col) printNl.
  "sélection au clavier, copier, coller"
  t text: 'hello world'.
  t handleKey: (Key withShift: Key right); handleKey: (Key withShift: Key right).
  t selectedText printNl.
  t handleKey: (Key withCtrl: 99).
  t handleKey: Key end; handleKey: (Key withCtrl: 118).
  t text printNl.
  t handleKey: (Key withAlt: 97).
  t selectedText size printNl.
  t handleKey: (Key withCtrl: 120).
  t text printNl.
  TextView clipboard printNl.
  t handleKey: (Key withCtrl: 118); handleKey: (Key withCtrl: 118).
  t text printNl.
  "sélection multi-ligne puis suppression"
  t text: 'un
deux
trois'.
  t handleKey: Key right.
  t handleKey: (Key withShift: down); handleKey: (Key withShift: down).
  t selectedText printNl.
  t handleKey: Key backspace.
  t text printNl.
  "mots"
  t text: 'foo bar baz'.
  t handleKey: Key end; handleKey: (Key withAlt: Key left).
  t col printNl.
  t handleKey: (Key withCtrl: Key left).
  t col printNl.
  t handleKey: (Key withCtrl: Key right).
  t col printNl.
  t handleKey: (Key withCtrl: 107).
  t text printNl.
  "collage multi-ligne"
  TextView clipboard: 'A
B'.
  t handleKey: (Key withCtrl: 118).
  t text printNl.
  t selectionOrLine printNl.
  "dessin : défilement, sélection, curseur"
  t text: 'l1
l2
l3
l4
l5'.
  t focused: true.
  t handleKey: Key pageDown.
  t top printNl.
  s := Screen width: 12 height: 3.
  t drawOnScreen: s.
  Transcript showCr: s text.
  (s cursorX -> s cursorY) printNl.
  t handleKey: (Key withShift: Key left).
  s := Screen width: 12 height: 3.
  t drawOnScreen: s.
  (Attr describe: (s attrAtX: 2 y: 1)) printNl.
  (Attr describe: (s attrAtX: 1 y: 1)) printNl.
  "défilement horizontal"
  t text: 'abcdefghijklmnopqrstuvwxyz'.
  t handleKey: Key end.
  s := Screen width: 12 height: 3.
  t drawOnScreen: s.
  (s lineAt: 0) printNl.
  s cursorX printNl.
  "souris : placer le curseur, sélectionner en glissant"
  t text: 'abc def
ghi jkl'.
  t handleMouse: (MouseEvent button: 0 action: 0 x: 1 y: 0).
  t handleMouse: (MouseEvent button: 0 action: 2 x: 2 y: 1).
  t handleMouse: (MouseEvent button: 0 action: 1 x: 2 y: 1).
  t selectedText printNl.
  "lecture seule"
  t readOnly: true.
  t handleKey: 120.
  t text printNl.
  (t handleKey: 120) printNl.
  t wantsTab printNl.

  "--- LineInput : validation et historique"
  acc := OrderedCollection new.
  input := LineInput new.
  input x: 0 y: 0 width: 10 height: 1.
  input onAccept: [:x | acc add: x].
  'ls' do: [:ch | input handleKey: ch value].
  input handleKey: enter.
  'pwd' do: [:ch | input handleKey: ch value].
  input handleKey: enter.
  acc asArray printNl.
  input text printNl.
  input handleKey: up.
  input text printNl.
  input handleKey: up; handleKey: up.
  input text printNl.
  input handleKey: down; handleKey: down.
  input text printNl.
  TextView clipboard: 'a
b'.
  input handleKey: (Key withCtrl: 118).
  input text printNl.
  input wantsTab printNl.

  "--- SplitView"
  sp := SplitView horizontal: {Label text: 'gauche'. Label text: 'droite'}.
  sp x: 0 y: 0 width: 21 height: 2.
  (sp children collect: [:v | v bounds]) printNl.
  sp weights: #(1 2).
  (sp children collect: [:v | v bounds]) printNl.
  s := Screen width: 21 height: 2.
  sp drawOnScreen: s.
  Transcript showCr: s text.
  (sp viewAtX: 8 y: 0) text printNl.
  ((sp viewAtX: 6 y: 0) == sp) printNl.
  "glisser le séparateur"
  (sp handleMouse: (MouseEvent button: 0 action: 0 x: 6 y: 0)) printNl.
  sp handleMouse: (MouseEvent button: 0 action: 2 x: 10 y: 0).
  sp handleMouse: (MouseEvent button: 0 action: 1 x: 10 y: 0).
  (sp children collect: [:v | v bounds]) printNl.
  (sp handleMouse: (MouseEvent button: 0 action: 0 x: 3 y: 0)) printNl.
  "vertical, 3 vues, focus"
  sp := SplitView vertical: {ListView new. TextView new. Label new}.
  sp x: 0 y: 0 width: 10 height: 11.
  (sp children collect: [:v | v bounds]) printNl.
  sp focusableViews size printNl.
  (sp children first parent == sp) printNl.

  "--- PopupMenu"
  got := OrderedCollection new.
  menu := PopupMenu entries: {'Ouvrir' -> [got add: #open]. 'Fermer' -> [got add: #close]. 'Quitter' -> [got add: #quit]}.
  menu onClose: [:e | got add: (e isNil ifTrue: [nil] ifFalse: [e key])].
  menu bounds printNl.
  menu fitAtX: 18 y: 5 in: (Rect x: 0 y: 0 width: 20 height: 6).
  menu bounds printNl.
  s := Screen width: 20 height: 6.
  menu drawOnScreen: s.
  Transcript showCr: s text.
  menu handleKey: down; handleKey: enter.
  got asArray printNl.
  got := OrderedCollection new.
  menu handleKey: $Q value.
  menu handleKey: Key escape.
  menu handleMouse: (MouseEvent button: 0 action: 0 x: 3 y: 1).
  menu handleMouse: (MouseEvent button: 0 action: 1 x: 3 y: 1).
  menu handleMouse: (MouseEvent button: 0 action: 0 x: 30 y: 1).
  got asArray printNl
]
