"Interface des conteneurs dans le bureau (pilotée au clavier) : outil « Conteneurs » (création par
 les invites, évaluation, erreur et sa pile, inspecteur, navigateur sur le conteneur avec
 compilation, limites, remise à zéro, oubli)"
Object subclass: WtUiHost [
  value [ ^#hote ]
]
Eval [
  | scr d type t s w ins b c |
  scr := Screen width: 120 height: 40.
  d := Desktop on: scr.
  type := [:str | str do: [:ch | d handleEvent: ch value]].
  ToolJob grace: 100000.
  "--- création par les invites (base, taille, limites)"
  t := WorldTool openIn: d.
  t window title printNl.
  t info text printNl.
  d handleEvent: $n value.
  d handleEvent: Key enter.
  d handleEvent: Key enter.
  d handleEvent: Key enter.
  d message printNl.
  s := t session.
  s printNl.
  t list items size printNl.
  ((t info text indexOfSubstring: 'copie de la session') > 0) printNl.
  "--- évaluation par la ligne du bas"
  d handleEvent: Key enter.
  (t window focusView == t input) printNl.
  type value: 'Transcript showCr: ''salut''. 6 * 7'.
  d handleEvent: Key enter.
  t logView text printNl.
  "erreur, puis ses détails (pile)"
  type value: 'WtUiHost new nope'.
  d handleEvent: Key enter.
  d message printNl.
  t window focusView: t list.
  d handleEvent: $e value.
  w := d windows last.
  w title printNl.
  d close: w.
  "--- inspecteur de la dernière valeur"
  t window focusView: t input.
  type value: 'Association key: #k value: {1. 2}'.
  d handleEvent: Key enter.
  t window focusView: t list.
  d handleEvent: $i value.
  ins := d windows last.
  ins title printNl.
  "self, key, value"
  d handleEvent: Key down.
  d handleEvent: Key down.
  d handleEvent: Key enter.
  d windows last title printNl.
  d handleEvent: Key left.
  d windows last title printNl.
  d close: d windows last.
  "--- navigateur du conteneur : compilation dans le conteneur seulement"
  c := t browse.
  b := c window.
  b title printNl.
  c selectClass: (c environment classNamed: 'WtUiHost').
  c target printNl.
  c source text: 'value [ ^#modifie ]'.
  c accept printNl.
  d message printNl.
  (s run: 'WtUiHost new value') text printNl.
  WtUiHost new value printNl.
  ((c menuEntries collect: [:e | e key]) includes: 'Vérifier le modèle') printNl.
  d close: b.
  "--- limites, remise à zéro, oubli"
  d handleEvent: $l value.
  d handleEvent: Key end.
  type value: ' temps=2000'.
  d handleEvent: Key enter.
  d message printNl.
  "priorité : p, texte proposé remplacé"
  d handleEvent: $p value.
  type value: '7'.
  d handleEvent: Key enter.
  d message printNl.
  {s priority. t list items first label} printNl.
  d handleEvent: $p value.
  type value: '12'.
  d handleEvent: Key enter.
  d message printNl.
  d handleEvent: $r value.
  d handleEvent: $o value.
  d message printNl.
  (s run: 'WtUiHost new value') text printNl.
  d handleEvent: $d value.
  d handleEvent: $o value.
  t list items size printNl.
  (WorldSession all includes: s) printNl.
  d close: t window.
  ToolJob grace: 1000
]
