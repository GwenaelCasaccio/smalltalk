"Éditeur de texte : indentation automatique (Entrée) et marge des numéros de ligne"
Eval [
  | s d ed v nl type key ctrl tab show |
  nl := String with: (Character value: 10).
  tab := String with: (Character value: 9).
  s := Screen width: 40 height: 12.
  d := Desktop on: s.
  type := [:str | str do: [:ch | d handleEvent: ch value]].
  key := [:k | d handleEvent: k].
  ctrl := [:ch | d handleEvent: (Key withCtrl: ch value)].
  show := [d draw. (s lines copyFrom: 2 to: 6) do: [:l | l printNl]].
  ed := TextEditor openIn: d.
  d toggleZoom.
  v := ed view.

  "Entrée reprend les blancs de tête"
  type value: 'si'.
  key value: Key enter.
  type value: '  bloc'.
  key value: Key enter.
  type value: 'suite'.
  v text printNl.
  (Array with: v row with: v col) printNl.
  "pas plus loin que le curseur"
  v row: 1 col: 1.
  key value: Key enter.
  v text printNl.
  "tabulations, et Entrée sur une sélection : indentation de la ligne où elle commence"
  v text: tab , 'x = 1'.
  v row: 0 col: 2.
  v startSelection.
  v row: 0 col: 4.
  key value: Key enter.
  v text printNl.
  "une seule annulation"
  ctrl value: $z.
  v text printNl.
  "Maj-Entrée n'indente pas (mode normal de TextView)"
  v text: '    a'.
  v moveToEnd.
  key value: (Key withShift: Key enter).
  v text printNl.

  "numéros de ligne : entrée du menu, marge à gauche, ligne du curseur, défilement"
  v text: 'un', nl, 'deux', nl, 'trois'.
  ((ed menuEntries collect: [:e | e key]) includes: 'Numéros de ligne') printNl.
  show value.
  ed toggleLineNumbers.
  ed showsLineNumbers printNl.
  ((ed menuEntries collect: [:e | e key]) includes: 'Masquer les numéros de ligne') printNl.
  show value.
  (ed window focusView == v) printNl.
  "la frappe va toujours dans la zone d'édition"
  type value: 'Z'.
  show value.
  "la marge s'élargit au-delà de 99 lignes"
  ed gutter bounds width printNl.
  v moveToEnd.
  1 to: 100 do: [:i | key value: Key enter].
  ed gutter bounds width printNl.
  v goToLine: 101.
  show value.
  "masquer"
  ed toggleLineNumbers.
  ed showsLineNumbers printNl.
  v text: 'un'.
  show value
]
