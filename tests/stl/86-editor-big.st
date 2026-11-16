"Éditeur de texte sur un gros fichier : PieceTable (lu à la demande), frappe, collage de plusieurs
 lignes, tout supprimer et annuler, enregistrement par morceaux (droits gardés, fichier temporaire
 renommé, relu ensuite), enregistrer sous, fichier changé sur le disque. Seuils réduits."
Eval [
  | s d ed nl type ctrl text pt t0 |
  nl := String with: (Character value: 10).
  s := Screen width: 70 height: 16.
  d := Desktop on: s.
  type := [:str | str do: [:ch | d handleEvent: ch value]].
  ctrl := [:ch | d handleEvent: (Key withCtrl: ch value)].
  TextEditor bigFileThreshold: 200.
  PieceTable chunk: 64.
  text := (1 to: 40) inject: '' into: [:a :i | a , 'ligne ' , i printString , ' é' , nl].
  Fs mkdir: '/b'.
  Fs chdir: '/b'.
  Fs write: '/b/gros.txt' with: text.
  Fs chmod: '/b/gros.txt' to: 416.
  Fs write: '/b/petit.txt' with: 'court'.

  ed := TextEditor openIn: d file: 'petit.txt'.
  ed isBigFile printNl.
  d close: ed window.

  ed := TextEditor openIn: d file: 'gros.txt'.
  {ed isBigFile. ed view lineCount. ed view buffer pieceCount > 1. ed isModified} printNl.
  d message printNl.
  (ed view text = text) printNl.
  d draw.
  (s lines detect: [:l | l includesSubstring: 'lu à la demande'] ifNone: [nil]) notNil printNl.

  "frappe au milieu, puis collage de trois lignes"
  ed view goToLine: 20.
  type value: 'X'.
  TextView clipboard: 'p1' , nl , 'p2' , nl , 'p3'.
  ctrl value: $v.
  {ed view row. ed view col. ed view lineCount} printNl.
  (ed view lineAt: 19) printNl.
  (ed view lineAt: 21) printNl.
  ed isModified printNl.

  "enregistrement : contenu, droits, pas de fichier temporaire, relu depuis le nouveau fichier"
  ctrl value: $s.
  d message printNl.
  ed isModified printNl.
  ((Fs read: '/b/gros.txt') = ed view text) printNl.
  (Fs read: '/b/gros.txt') splitLines size printNl.
  (Fs mode: '/b/gros.txt') printNl.
  (Fs exists: '/b/gros.txt.st-save') printNl.
  {ed view buffer path. ed view buffer pieceCount > 1. ed view row. ed view col} printNl.
  "annuler après l'enregistrement : la frappe d'avant revient"
  ctrl value: $z.
  ctrl value: $z.
  (ed view lineAt: 19) printNl.
  ed isModified printNl.
  ctrl value: $y.
  ctrl value: $y.
  ed isModified printNl.

  "tout supprimer en une fois, puis annuler"
  ctrl value: $a.
  d handleEvent: Key backspace.
  {ed view lineCount. ed view text} printNl.
  ctrl value: $z.
  (ed view text = (Fs read: '/b/gros.txt')) printNl.

  "enregistrer sous : l'original n'est pas touché"
  type value: 'Y'.
  ed saveAs.
  type value: '/b/copie.txt'.
  d handleEvent: Key enter.
  ed path printNl.
  ((Fs read: '/b/copie.txt') = ed view text) printNl.
  ((Fs read: '/b/gros.txt') = ed view text) printNl.
  ed view buffer path printNl.

  "fichier lu à la demande changé par un autre programme : enregistrement refusé"
  Fs write: '/b/copie.txt' with: 'remplacé'.
  type value: 'Z'.
  ctrl value: $s.
  d message printNl.
  (Fs read: '/b/copie.txt') printNl.
  ed isModified printNl.
  d forceClose: ed window.

  "recherche dans le gros fichier"
  ed := TextEditor openIn: d file: 'gros.txt'.
  (ed view find: 'ligne 33 ' fromRow: 0 col: 0 wrap: false) printNl.
  d forceClose: ed window.

  "remplacer partout (annulation : seules les lignes touchées), une sélection par occurrence,
   sélection verticale, numéros de ligne"
  ed := TextEditor openIn: d file: 'gros.txt'.
  t0 := ed view text.
  (ed view replaceAll: 'é' with: 'E' fromRow: 0 col: 0) printNl.
  (ed view text occurrencesOfString: 'é') printNl.
  (ed view lineAt: 5) printNl.
  ed view undoStack last isBatch printNl.
  ctrl value: $z.
  (ed view text = t0) printNl.
  ctrl value: $y.
  (ed view lineAt: 5) printNl.
  ctrl value: $z.
  (ed view selectAllOccurrences: 'ligne 3') printNl.
  type value: '#'.
  (ed view text occurrencesOfString: '#') printNl.
  (ed view lineAt: 2) printNl.
  d handleEvent: Key escape.
  ctrl value: $z.
  (ed view text = t0) printNl.
  ed view goToLine: 10.
  d handleEvent: (Key withAlt: 98).
  3 timesRepeat: [d handleEvent: (Key withShift: Key down)].
  type value: '>'.
  ((ed view linesFrom: 9 to: 13) collect: [:l | l first]) printNl.
  ed toggleLineNumbers.
  ed gutter preferredWidth printNl.
  d draw.
  (s lines detect: [:l | l includesSubstring: '10 │>ligne 10'] ifNone: [nil]) notNil printNl.
  d forceClose: ed window.
  TextEditor bigFileThreshold: 1048576.
  PieceTable chunk: 65536
]
