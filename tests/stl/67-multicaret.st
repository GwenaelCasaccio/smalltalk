"Curseurs multiples et sélection verticale (tous les TextView) : Ctrl-Maj-↑/↓, Alt-J (occurrence
 suivante), Alt-B + Maj-flèches (rectangle), Alt-clic, Alt-glisser, Échap ; frappe, effacement,
 copier/coller, annulation groupée, fusion ; éditeur : Ctrl-D, Alt-Entrée dans la recherche"
Eval [
  | v nl key type st li s d ed alt ctrl cs |
  nl := String with: (Character value: 10).
  v := TextView new.
  v bounds: (Rect x: 0 y: 0 width: 40 height: 10).
  key := [:k | v handleKey: k].
  type := [:str | (Utf8 decode: str) do: [:c | v handleKey: c]].
  alt := [:c | Key withAlt: c value].
  ctrl := [:c | Key withCtrl: c value].
  cs := [:k | Key withShift: (Key withCtrl: k)].
  st := [(Array with: v caretCount with: v text) printNl].

  "--- curseurs au-dessous, frappe sur toutes les lignes, une seule annulation"
  v text: 'abcd' , nl , 'efgh' , nl , 'ij' , nl , 'klmn'.
  v row: 0 col: 2.
  key value: (cs value: Key down).
  key value: (cs value: Key down).
  v caretCount printNl.
  type value: 'XY'.
  st value.
  v undo.
  st value.
  "effacer, supprimer, nouvelle ligne"
  v row: 0 col: 2.
  key value: (cs value: Key down).
  key value: Key backspace.
  st value.
  key value: Key delete.
  st value.
  key value: Key enter.
  st value.
  v undo. v undo. v undo.
  st value.
  "déplacements de tous les curseurs ; ils fusionnent quand ils se rejoignent"
  v row: 1 col: 1.
  key value: (cs value: Key up).
  key value: Key right.
  (Array with: v row with: v col with: (v carets collect: [:c | (c at: 1) -> (c at: 2)])) printNl.
  key value: Key up.
  v caretCount printNl.
  "Échap : un seul curseur"
  key value: (cs value: Key down).
  v caretCount printNl.
  key value: Key escape.
  v caretCount printNl.

  "--- Alt-J : le mot, puis chaque occurrence suivante ; la frappe les remplace"
  v text: 'foo bar foo baz foo'.
  v row: 0 col: 1.
  key value: (alt value: $j).
  v selectedText printNl.
  key value: (alt value: $j).
  key value: (alt value: $j).
  v caretCount printNl.
  key value: (alt value: $j).
  v caretCount printNl.
  "copier : une ligne par sélection ; coller autant de lignes que de curseurs : une par curseur"
  key value: (ctrl value: $c).
  TextView clipboard printNl.
  TextView clipboard: 'a' , nl , 'b' , nl , 'c'.
  key value: (ctrl value: $v).
  st value.
  TextView clipboard: 'z'.
  key value: (ctrl value: $v).
  st value.
  "couper"
  v text: 'un deux un'.
  v selectAllOccurrences: 'un'.
  key value: (ctrl value: $x).
  st value.
  TextView clipboard printNl.
  (v selectAllOccurrences: 'absent') printNl.

  "--- sélection verticale : Alt-B puis Maj-flèches"
  v text: 'abcdef' , nl , 'gh' , nl , 'ijklmn' , nl , 'é日本x'.
  v row: 0 col: 1.
  key value: (alt value: $b).
  v isRectangle printNl.
  key value: (Key withShift: Key down).
  key value: (Key withShift: Key down).
  key value: (Key withShift: Key down).
  key value: (Key withShift: Key right).
  key value: (Key withShift: Key right).
  v caretCount printNl.
  key value: (ctrl value: $c).
  TextView clipboard printNl.
  type value: '-'.
  st value.
  v isRectangle printNl.
  v undo.
  "Alt-B de nouveau : fin du mode (les curseurs restent)"
  v row: 0 col: 0.
  key value: (alt value: $b).
  key value: (Key withShift: Key down).
  key value: (alt value: $b).
  v isRectangle printNl.
  v caretCount printNl.

  "--- souris : Alt-clic ajoute ou retire un curseur ; Alt-glisser trace un rectangle"
  v text: 'aaaa' , nl , 'bbbb' , nl , 'cccc'.
  v row: 0 col: 0.
  v handleMouse: (MouseEvent from: (MouseEvent encode: 0 action: 0 x: 2 y: 1 mods: 2)).
  v handleMouse: (MouseEvent from: (MouseEvent encode: 0 action: 1 x: 2 y: 1 mods: 2)).
  v caretCount printNl.
  v handleMouse: (MouseEvent from: (MouseEvent encode: 0 action: 0 x: 2 y: 1 mods: 2)).
  v handleMouse: (MouseEvent from: (MouseEvent encode: 0 action: 1 x: 2 y: 1 mods: 2)).
  v caretCount printNl.
  v handleMouse: (MouseEvent from: (MouseEvent encode: 0 action: 0 x: 1 y: 0 mods: 2)).
  v handleMouse: (MouseEvent from: (MouseEvent encode: 0 action: 2 x: 3 y: 2 mods: 2)).
  v handleMouse: (MouseEvent from: (MouseEvent encode: 0 action: 1 x: 3 y: 2 mods: 2)).
  v caretCount printNl.
  key value: (ctrl value: $c).
  TextView clipboard printNl.
  "un clic simple : un seul curseur"
  v handleMouse: (MouseEvent from: (MouseEvent encode: 0 action: 0 x: 0 y: 0 mods: 0)).
  v caretCount printNl.
  "dessin : les curseurs secondaires en vidéo inverse"
  v text: 'ab' , nl , 'cd'.
  v row: 0 col: 1.
  key value: (cs value: Key down).
  s := Screen width: 40 height: 10.
  v drawOnScreen: s.
  (Attr has: Attr inverse in: (s attrAtX: 1 y: 0)) printNl.
  (Attr has: Attr inverse in: (s attrAtX: 1 y: 1)) printNl.

  "--- une ligne de saisie : pas de curseurs multiples"
  li := LineInput new.
  li bounds: (Rect x: 0 y: 0 width: 20 height: 1).
  li text: 'abc'.
  li handleKey: (cs value: Key down).
  li caretCount printNl.

  "--- éditeur : Ctrl-D, Alt-Entrée dans la barre de recherche, nombre de curseurs dans l'état"
  s := Screen width: 70 height: 16.
  d := Desktop on: s.
  ed := TextEditor openIn: d.
  ed view text: 'chat chien chat' , nl , 'le chat'.
  ed view row: 0 col: 1.
  d handleEvent: (ctrl value: $d).
  d handleEvent: (ctrl value: $d).
  ed view caretCount printNl.
  ed view clearCarets.
  d handleEvent: (ctrl value: $f).
  (Utf8 decode: 'chat') do: [:c | d handleEvent: c].
  d handleEvent: (Key withAlt: Key enter).
  ed view caretCount printNl.
  d message printNl.
  d draw.
  (s lines anySatisfy: [:l | l includesSubstring: '3 curseurs']) printNl.
  (Utf8 decode: 'CHAT') do: [:c | d handleEvent: c].
  ed view text printNl
]
