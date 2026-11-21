"Interface des conteneurs et des sessions Lisp dans le bureau (pilotée au clavier) : outil
 « Conteneurs » (création par les invites, évaluation, erreur et sa pile, inspecteur, navigateur sur
 le conteneur avec compilation, limites, remise à zéro, oubli), outil « Mise au point Lisp »
 (sessions sur un fichier et sur un texte de l'éditeur, débogueur dont la fermeture garde la session,
 redémarrage, fermeture, oubli)"
Object subclass: WtUiHost [
  value [ ^#hote ]
]
Eval [
  | scr d type t s w ins b c lt ls sess ed dbg |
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
  "--- sessions Lisp : fichier dans une VM imbriquée"
  Fs write: 'prog.lisp' with: '(define (sq x) (* x x))
(print (sq 3))
(print (sq 4))'.
  lt := LispSessionsTool openIn: d.
  lt window title printNl.
  d handleEvent: $n value.
  type value: 'prog.lisp'.
  d handleEvent: Key enter.
  sess := LispSession all last.
  sess name printNl.
  sess kindLabel printNl.
  dbg := d windows last.
  dbg title printNl.
  d handleEvent: $c value.
  sess stateLabel printNl.
  sess debuggee output printNl.
  "fermer la fenêtre garde la session ; Entrée la rouvre"
  d close: dbg.
  sess isClosed printNl.
  sess window printNl.
  d activate: lt window.
  lt window focusView: lt list.
  lt list selectItem: sess.
  d handleEvent: Key enter.
  d windows last title printNl.
  sess window notNil printNl.
  d close: d windows last.
  "redémarrer, fermer, redémarrer (rouverte), oublier"
  d activate: lt window.
  lt window focusView: lt list.
  d handleEvent: $r value.
  d message printNl.
  sess stateLabel printNl.
  d handleEvent: $d value.
  sess isClosed printNl.
  sess stateLabel printNl.
  d handleEvent: $r value.
  sess isClosed printNl.
  ((lt info text indexOfSubstring: 'VM imbriquée') > 0) printNl.
  d handleEvent: $x value.
  (LispSession all includes: sess) printNl.
  "fichier absent : refusé par la boîte de dialogue, qui reste ouverte"
  d handleEvent: $n value.
  type value: 'absent.lisp'.
  d handleEvent: Key enter.
  (d overlay message startsWith: 'Fichier absent') printNl.
  d handleEvent: Key escape.
  "--- depuis l'éditeur de texte"
  ed := TextEditor openIn: d.
  ed view text: '(print (+ 1 2))'.
  ((ed menuEntries collect: [:e | e key]) includes: 'Déboguer ce fichier Lisp') printNl.
  ed debugLisp.
  d windows last title printNl.
  LispSession all last stateLabel printNl.
  d handleEvent: $c value.
  LispSession all last debuggee output printNl.
  "erreur de compilation"
  ed view text: '(print nope)'.
  ed debugLisp.
  d message printNl.
  LispSession all do: [:x | x close].
  ToolJob grace: 1000
]
