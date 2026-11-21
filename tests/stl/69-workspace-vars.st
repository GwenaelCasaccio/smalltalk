"Workspace : volet latéral des variables de la session affectées dans le Workspace (nom, type,
 valeur), relu après chaque évaluation ; les temporaires déclarés n'y sont pas ; Alt-V le masque"
Eval [
  | d s ws ctrl |
  ctrl := [:c | Key withCtrl: c value].
  s := Screen width: 100 height: 26.
  d := Desktop on: s.
  ws := Workspace openIn: d.
  ws showsVariablesPane printNl.
  ws varPane list items printNl.
  ws editor text: '| t | t := 5. wvA := 3. wvB := ''x''. wvA + t'.
  ws editor row: 0 col: 0.
  d handleEvent: (ctrl value: $d).
  ws varPane list items printNl.
  ws varPane list labels do: [:l | l displayNl].
  ws editor text: 'wvA := wvA + 1. wvC := #(1 2)'.
  d handleEvent: (ctrl value: $d).
  ws varPane list labels do: [:l | l displayNl].
  d draw.
  (s lines copyFrom: 1 to: 8) do: [:l | l displayNl].
  ((s lines detect: [:l | (l indexOfSubstring: 'Variables (3)') > 0] ifNone: [nil]) notNil) printNl.
  d handleEvent: (Key withAlt: $v value).
  ws showsVariablesPane printNl.
  d draw.
  (s lines select: [:l | (l indexOfSubstring: 'Variables (') > 0]) do: [:l | l displayNl].
  d handleEvent: (Key withAlt: $v value).
  ws showsVariablesPane printNl
]
