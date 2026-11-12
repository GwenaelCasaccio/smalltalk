"Éditeur de texte : rechercher (Ctrl-F, Ctrl-G), remplacer (Ctrl-R : o/n/t), aller à la ligne (Ctrl-L) ;
 TextView find:fromRow:col:wrap:, findNext:, replaceAll:with:fromRow:col:, goToLine:"
Eval [
  | s d ed v nl type key ctrl sel |
  nl := String with: (Character value: 10).
  s := Screen width: 60 height: 16.
  d := Desktop on: s.
  type := [:str | str do: [:ch | d handleEvent: ch value]].
  key := [:k | d handleEvent: k].
  ctrl := [:ch | d handleEvent: (Key withCtrl: ch value)].
  sel := [(Array with: v row with: v col with: v selectedText) printNl].
  Fs mkdir: '/f'.
  Fs chdir: '/f'.
  Fs write: '/f/t.txt' with: 'chat chien', nl, 'le chat dort', nl, 'rien', nl, 'chat'.
  ed := TextEditor openIn: d file: 't.txt'.
  v := ed view.

  "TextView seule"
  (v find: 'chat' fromRow: 0 col: 0 wrap: false) printNl.
  (v find: 'chat' fromRow: 0 col: 1 wrap: false) printNl.
  (v find: 'chat' fromRow: 3 col: 1 wrap: false) printNl.
  (v find: 'chat' fromRow: 3 col: 1 wrap: true) printNl.
  (v find: 'absent' fromRow: 0 col: 0 wrap: true) printNl.
  (v find: '' fromRow: 0 col: 0 wrap: true) printNl.

  "Ctrl-F : barre en haut de la fenêtre (pas d'invite du bureau) ; chaque frappe sélectionne la
   première occurrence depuis le curseur"
  ctrl value: $f.
  d overlay printNl.
  ed barMode printNl.
  ed findBar label printNl.
  (ed window focusView == ed findBar field) printNl.
  d draw.
  (s lines anySatisfy: [:x | x includesSubstring: '║Rechercher : ']) printNl.
  type value: 'ch'.
  sel value.
  type value: 'ien'.
  sel value.
  type value: 'x'.
  sel value.
  d message printNl.
  key value: Key backspace.
  key value: Key backspace.
  key value: Key backspace.
  key value: Key backspace.
  sel value.
  "Entrée : la suivante, la barre reste ouverte ; Ctrl-G aussi"
  type value: 'at'.
  sel value.
  key value: Key enter.
  sel value.
  ed barMode printNl.
  ctrl value: $g.
  sel value.
  ctrl value: $g.
  sel value.
  d message printNl.
  "Échap ferme la barre et garde la sélection ; le focus revient au texte"
  key value: Key escape.
  ed barMode printNl.
  (ed window focusView == v) printNl.
  sel value.
  d draw.
  (s lines anySatisfy: [:x | x includesSubstring: '║Rechercher']) printNl.
  "Ctrl-G sans barre : suivante du dernier motif"
  ctrl value: $g.
  sel value.
  "Ctrl-F propose le dernier motif (sélectionné : taper le remplace)"
  ctrl value: $f.
  ed findBar text printNl.
  ed findBar field selectedText printNl.
  type value: 'zzz'.
  d message printNl.
  key value: Key escape.
  ed lastSearch printNl.
  "un clic dans le texte ferme la barre"
  ctrl value: $f.
  ed window focusView: v.
  ed barMode printNl.

  "aller à la ligne : même barre, fermée par Entrée"
  ctrl value: $l.
  ed findBar label printNl.
  ed findBar text printNl.
  type value: '3'.
  key value: Key enter.
  (Array with: v row with: v col with: v hasSelection) printNl.
  ctrl value: $l.
  type value: '99'.
  key value: Key enter.
  v row printNl.
  ctrl value: $l.
  type value: 'x'.
  key value: Key enter.
  d message printNl.

  "remplacer, depuis le début : n passe, o remplace, t remplace le reste en une annulation"
  v row: 0 col: 0.
  ctrl value: $r.
  type value: 'chat'.
  key value: Key enter.
  d overlay label printNl.
  type value: 'CHAT'.
  key value: Key enter.
  d overlay label printNl.
  sel value.
  type value: 'n'.
  sel value.
  type value: 'o'.
  v text printNl.
  sel value.
  type value: 't'.
  v text printNl.
  d message printNl.
  ed isModified printNl.
  "annuler : le « tout » d'un coup, puis le remplacement unique"
  ctrl value: $z.
  v text printNl.
  ctrl value: $z.
  v text printNl.
  ed isModified printNl.

  "remplacement dont le résultat contient le motif : pas de boucle"
  v text: 'a a a'.
  (v replaceAll: 'a' with: 'aa' fromRow: 0 col: 0) printNl.
  v text printNl.
  (Array with: v row with: v col) printNl.
  (v replaceAll: 'zz' with: 'y' fromRow: 0 col: 0) printNl.
  "depuis une colonne : seulement après"
  v text: 'xa xa', nl, 'xa'.
  (v replaceAll: 'xa' with: 'Y' fromRow: 0 col: 1) printNl.
  v text printNl.

  "Échap pendant le remplacement : arrêt, rien de plus (le texte proposé est sélectionné : taper le remplace)"
  v text: 'b b b'.
  v row: 0 col: 0.
  ctrl value: $r.
  type value: 'b'.
  key value: Key enter.
  type value: 'c'.
  key value: Key enter.
  type value: 'o'.
  v text printNl.
  key value: Key escape.
  d overlay printNl.
  type value: 'o'.
  v text printNl.

  "depuis le milieu : reprise au début, arrêt au point de départ"
  v text: 'x1 x2 x3 x4'.
  v row: 0 col: 6.
  ctrl value: $r.
  type value: 'x'.
  key value: Key enter.
  type value: 'Y'.
  key value: Key enter.
  sel value.
  type value: 'o'.
  sel value.
  type value: 'n'.
  sel value.
  type value: 'o'.
  sel value.
  type value: 'o'.
  v text printNl.
  d message printNl.
  d overlay printNl.
  "t après la reprise : seulement jusqu'au point de départ ; t avant : le reste puis le début"
  v text: 'x1 x2 x3 x4'.
  v row: 0 col: 6.
  ctrl value: $r.
  key value: Key enter.
  key value: Key enter.
  type value: 'n'.
  type value: 'n'.
  sel value.
  type value: 't'.
  v text printNl.
  d message printNl.
  v text: 'x1 x2 x3 x4'.
  v row: 0 col: 6.
  ctrl value: $r.
  key value: Key enter.
  key value: Key enter.
  type value: 'n'.
  type value: 't'.
  v text printNl.
  d message printNl.
  ctrl value: $z.
  v text printNl.
  "la sélection courante (Ctrl-F puis Ctrl-R) est la première occurrence proposée"
  v text: 'ab ab'.
  v selectFrom: 0 col: 3 to: 0 col: 5.
  ctrl value: $r.
  type value: 'ab'.
  key value: Key enter.
  type value: 'c'.
  key value: Key enter.
  sel value.
  type value: 'o'.
  sel value.
  type value: 'o'.
  v text printNl.
  d message printNl.

  "menu de la fenêtre"
  (ed menuEntries collect: [:e | e key]) printNl.
  "invite à choix : touches inconnues ignorées, majuscules acceptées"
  d choose: 'Choix' keys: 'ab' then: [:k | k printNl].
  d overlay label printNl.
  type value: 'z'.
  d overlay isNil printNl.
  type value: 'B'
]
