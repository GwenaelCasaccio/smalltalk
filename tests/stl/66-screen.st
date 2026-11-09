Eval [
  | s c sub out r a |
  "--- Utf8 decode"
  (Utf8 decode: 'aé€😀') asArray printNl.

  "--- Rect"
  r := Rect x: 2 y: 1 width: 10 height: 5.
  r printNl.
  r right printNl.
  r bottom printNl.
  (r containsX: 2 y: 1) printNl.
  (r containsX: 12 y: 1) printNl.
  (r intersect: (Rect x: 8 y: 3 width: 10 height: 10)) printNl.
  (r intersect: (Rect x: 20 y: 3 width: 1 height: 1)) isEmpty printNl.
  (r merge: (Rect x: 0 y: 0 width: 1 height: 1)) printNl.
  (r insetBy: 1) printNl.
  (r topRows: 1) printNl.
  (r withoutTop: 1) printNl.
  (r rightColumns: 3) printNl.
  (r = (Rect x: 2 y: 1 width: 10 height: 5)) printNl.

  "--- Attr"
  a := (Attr fg: 1 bg: 4) + Attr bold.
  (Attr describe: a) printNl.
  (Attr describe: (Attr with: a fg: 200)) printNl.
  (Attr describe: (Attr with: a bg: 0)) printNl.
  (Attr describe: Attr plain) printNl.
  (Attr sgr: a) size printNl.
  ((Attr sgr: (Attr fg: 200) + Attr inverse) copyFrom: 2 to: (Attr sgr: (Attr fg: 200) + Attr inverse) size) printNl.

  "--- Screen + Canvas"
  s := Screen width: 20 height: 6.
  c := Canvas on: s.
  c box: (Rect x: 0 y: 0 width: 20 height: 6) style: #single title: 'Titre' attr: 0.
  c text: 'Héllo' x: 2 y: 1 attr: Attr bold.
  (c text: 'abc' x: 2 y: 2) printNl.
  "sous-canevas : coordonnées relatives et clip"
  sub := c sub: (Rect x: 10 y: 2 width: 5 height: 2).
  sub width printNl.
  sub text: '123456789' x: 0 y: 0.
  sub text: 'zz' x: -1 y: 1.
  sub text: 'hors' x: 0 y: 5.
  sub fill: (Rect x: 3 y: 1 width: 10 height: 10) code: 35 attr: 0.
  c text: 'tronqué-très-long' x: 2 y: 3 width: 8 attr: 0.
  c box: (Rect x: 1 y: 4 width: 1 height: 1) attr: 0.
  Transcript showCr: s text.
  ((s attrAtX: 2 y: 1) = Attr bold) printNl.
  (Attr describe: (s attrAtX: 3 y: 1)) printNl.
  (s charAtX: 0 y: 0) printNl.
  (s lineAt: 5) printNl.

  "--- styles de cadre"
  s := Screen width: 6 height: 3.
  (Canvas on: s) box: s bounds style: #double attr: 0.
  Transcript showCr: s text.
  (Canvas on: s) box: s bounds style: #rounded attr: 0.
  Transcript showCr: s text.

  "--- rendu différentiel"
  s := Screen width: 10 height: 3.
  c := Canvas on: s.
  c text: 'ab' x: 0 y: 0.
  out := s render.
  s lastCells printNl.
  out := s render.
  s lastCells printNl.
  c text: 'X' x: 5 y: 2 attr: (Attr fg: 2).
  out := s render.
  s lastCells printNl.
  (out includesSubstring: (Ansi moveTo: 3 column: 6)) printNl.
  (out includesSubstring: (Attr sgr: (Attr fg: 2))) printNl.
  "même contenu réécrit : rien à émettre"
  c text: 'X' x: 5 y: 2 attr: (Attr fg: 2).
  s render.
  s lastCells printNl.
  "changement d'attribut seul"
  c text: 'X' x: 5 y: 2 attr: (Attr fg: 3).
  s render.
  s lastCells printNl.
  "cellules contiguës : un seul déplacement de curseur"
  c text: 'mnop' x: 3 y: 1.
  out := s render.
  ((out occurrencesOfString: (Ansi escape, '[')) ) printNl.
  s invalidate.
  s render.
  s lastCells printNl.
  "curseur"
  c cursorX: 4 y: 1.
  out := s render.
  (out endsWith: (Ansi moveTo: 2 column: 5), Ansi showCursor) printNl.
  s hideCursor.
  (s render endsWith: Ansi showCursor) printNl.
  "redimensionnement"
  s resizeTo: 4 height: 2.
  s text isEmpty printNl.
  s render.
  s lastCells printNl.
  "arguments invalides : erreurs Smalltalk, pas de plantage"
  ([Screen basicNew render] on: Error do: [:e | e messageText]) printNl.
  ([(Screen width: 2 height: 2) text: 3 x: 0 y: 0 attr: 0 clip: (Rect x: 0 y: 0 width: 2 height: 2) max: -1 pad: false] on: Error do: [:e | e messageText]) printNl.
  ([(Array new: 3) from: 2 to: 5 put: 0] on: Error do: [:e | e messageText]) printNl.
  ((Array new: 3) from: 2 to: 3 put: 7; yourself) printNl.
  "texte hors de l'écran : ignoré sans erreur"
  s := Screen width: 3 height: 2.
  ((Canvas on: s) text: 'abcdef' x: -2 y: 1) printNl.
  ((Canvas on: s) text: 'abc' x: 0 y: 9) printNl.
  s text printNl
]
