"Effacer un mot (TextView, donc LineInput et les textes du bureau) : Ctrl-Retour arrière (aussi ^H
 et Alt-Retour arrière) avant le curseur, Ctrl-Suppr (ou Alt-Suppr) après ; chaque effacement est
 une étape d'annulation (Ctrl-Z, Ctrl-Y) ; UTF-8 ; en début de ligne : comme Retour arrière"
Eval [
  | f k t |
  k := [:v :ev | v handleKey: ev. v text printNl].
  f := LineInput new.
  f text: 'bonjour le monde'.
  f moveToEnd.
  k value: f value: (Key withCtrl: Key backspace).
  k value: f value: (Key withCtrl: Key backspace).
  "annuler, rétablir"
  k value: f value: (Key withCtrl: 122).
  k value: f value: (Key withCtrl: 122).
  k value: f value: (Key withCtrl: 121).
  "^H (ce qu'envoient la plupart des terminaux) et Alt-Retour arrière"
  f text: 'un deux trois'. f moveToEnd.
  k value: f value: (Key withCtrl: 104).
  k value: f value: (Key withAlt: Key backspace).
  "après le curseur"
  f text: 'bonjour le monde'.
  f handleKey: Key home.
  k value: f value: (Key withCtrl: Key delete).
  k value: f value: (Key withAlt: Key delete).
  k value: f value: (Key withCtrl: 122).
  "UTF-8 : un mot accentué entier"
  f text: 'café crème'. f moveToEnd.
  k value: f value: (Key withCtrl: Key backspace).
  "une sélection : effacée comme par Retour arrière"
  f text: 'abc def'.
  f handleKey: (Key withCtrl: 97).
  k value: f value: (Key withCtrl: Key backspace).
  "plusieurs lignes : en début de ligne, la ligne rejoint la précédente ; annulable"
  t := TextView new.
  t text: 'ligne un
deux'.
  t row: 1 col: 0.
  k value: t value: (Key withCtrl: Key backspace).
  k value: t value: (Key withCtrl: Key backspace).
  k value: t value: (Key withCtrl: 122).
  k value: t value: (Key withCtrl: 122)
]
