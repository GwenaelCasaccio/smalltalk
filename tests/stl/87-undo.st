"Annuler / rétablir dans TextView : regroupement par mot, opérations, version"
Eval [
  | v type key nl v0 |
  nl := String with: (Character value: 10).
  v := TextView new.
  v bounds: (Rect x: 0 y: 0 width: 40 height: 10).
  v text: ''.
  type := [:s | s do: [:ch | v handleKey: ch value]].
  key := [:k | v handleKey: k].
  v0 := v version.

  "par mot : « bonjour » puis « tout » puis « le monde »"
  type value: 'bonjour tout le'.
  v text printNl.
  key value: (Key withCtrl: 122).
  v text printNl.
  key value: (Key withCtrl: 122).
  v text printNl.
  key value: (Key withCtrl: 122).
  v text printNl.
  key value: (Key withCtrl: 122).
  v text printNl.
  (v version = v0) printNl.
  v canUndo printNl.
  "rétablir"
  key value: (Key withCtrl: 121).
  key value: (Key withCtrl: 121).
  v text printNl.
  "une nouvelle frappe efface « rétablir »"
  type value: 'X'.
  v canRedo printNl.

  "un déplacement ferme le mot"
  v text: ''.
  type value: 'ab'.
  key value: Key left.
  type value: 'c'.
  v text printNl.
  key value: (Key withCtrl: 122).
  v text printNl.

  "saut de ligne, retour arrière, suppression, coller, couper"
  v text: 'un', nl, 'deux'.
  key value: Key end.
  key value: Key enter.
  v lineCount printNl.
  key value: (Key withCtrl: 122).
  v text printNl.
  v row: 1 col: 0.
  key value: Key backspace.
  v text printNl.
  key value: (Key withCtrl: 122).
  v text printNl.
  v row printNl.
  v row: 0 col: 0.
  key value: Key delete.
  key value: (Key withCtrl: 122).
  v text printNl.
  TextView clipboard: 'AA', nl, 'BB'.
  key value: (Key withCtrl: 118).
  v text printNl.
  key value: (Key withCtrl: 122).
  v text printNl.
  v selectAll.
  key value: (Key withCtrl: 120).
  v text printNl.
  key value: (Key withCtrl: 122).
  v text printNl.
  "Ctrl-K"
  v row: 0 col: 1.
  key value: (Key withCtrl: 107).
  v text printNl.
  key value: (Key withCtrl: 122).
  v text printNl.

  "lecture seule et sortie ajoutée par programme : pas d'historique"
  v text: ''.
  v appendText: 'sortie'.
  v canUndo printNl
]
