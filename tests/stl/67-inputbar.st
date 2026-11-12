"Barre de saisie réutilisable (InputBar) et cadre à barre (BarFrame)"
Eval [
  | s d bar list frame w log typeIn line |
  s := Screen width: 60 height: 12.
  d := Desktop on: s.
  log := OrderedCollection new.
  typeIn := [:str | (Utf8 decode: str) do: [:c | d handleEvent: c]].
  line := [(s lines detect: [:x | x includesSubstring: 'Chercher'] ifNone: ['']) trimSeparators].
  bar := InputBar new.
  bar label: 'Chercher :';
    placeholder: 'texte à chercher';
    onAccept: [:t | log add: 'accepte ' , t];
    onCancel: [log add: 'annule'];
    onChange: [:t | log add: 'change ' , t];
    onDeactivate: [log add: 'fin'].
  list := ListView new items: #('un' 'deux' 'trois'); yourself.
  frame := BarFrame new.
  frame bar: bar; body: list.
  w := d open: frame title: 'Essai'.
  w focusView: list.
  "inactive : texte d'aide (le champ n'est pas focalisable)"
  d draw.
  line value printNl.
  w focusables size printNl.
  "affichage fourni par un bloc"
  bar display: ['Résultat : 3'].
  d draw.
  line value printNl.
  "activation : focus au champ, texte proposé sélectionné, la frappe le remplace"
  bar activate: 'ancien'.
  bar isActive printNl.
  (w focusView == bar field) printNl.
  bar field selectedText printNl.
  typeIn value: 'ab'.
  bar text printNl.
  d draw.
  line value printNl.
  "Entrée : onAccept puis fin, le focus revient à la liste"
  d handleEvent: Key enter.
  bar isActive printNl.
  (w focusView == list) printNl.
  log asArray printNl.
  log removeAll.
  "Échap : onCancel, rien d'accepté"
  bar activate: ''.
  typeIn value: 'x'.
  d handleEvent: Key escape.
  log asArray printNl.
  (w focusView == list) printNl.
  log removeAll.
  "historique : ↑ rappelle les textes acceptés"
  bar activate: ''.
  d handleEvent: Key up.
  bar text printNl.
  d handleEvent: Key escape.
  log removeAll.
  "keepOpen : Entrée laisse la barre active (recherche suivante…)"
  bar keepOpen: true.
  bar activate: 'z'.
  d handleEvent: Key enter.
  d handleEvent: Key enter.
  bar isActive printNl.
  log asArray printNl.
  bar keepOpen: false.
  "le focus part ailleurs : la barre se désactive"
  w focusView: list.
  bar isActive printNl.
  log removeAll.
  "complétion : préfixe commun, puis chaque candidat ; Tab va au champ (wantsTab)"
  bar completer: [:t | #('alpha' 'alphabet' 'alpin' 'beta') select: [:c | c startsWith: t]].
  bar activate: ''.
  typeIn value: 'al'.
  d handleEvent: Key tab.
  bar text printNl.
  d handleEvent: Key tab.
  bar text printNl.
  d handleEvent: Key tab.
  bar text printNl.
  d handleEvent: Key tab.
  bar text printNl.
  d handleEvent: Key tab.
  bar text printNl.
  typeIn value: 'b'.
  d handleEvent: Key tab.
  bar text printNl.
  d handleEvent: Key escape.
  "sans complétion, Tab change de focus"
  bar completer: nil.
  bar field wantsTab printNl.
  "un clic sur la barre inactive l'active avec le texte affiché (ou onClick:)"
  d handleEvent: (MouseEvent encode: 0 action: 0 x: 20 y: 3 mods: 0).
  d handleEvent: (MouseEvent encode: 0 action: 1 x: 20 y: 3 mods: 0).
  bar isActive printNl.
  bar field selectedText printNl.
  d handleEvent: Key escape.
  bar onClick: [log add: 'clic'].
  log removeAll.
  d handleEvent: (MouseEvent encode: 0 action: 0 x: 20 y: 3 mods: 0).
  log asArray printNl.
  "pas de saut de ligne dans le champ"
  bar activate: ''.
  bar field insert: 'a', (String with: (Character value: 10)), 'b'.
  bar text printNl.
  d handleEvent: Key escape.
  "BarFrame : barre masquée, le corps prend toute la place"
  frame children size printNl.
  list bounds y printNl.
  frame showBar: false.
  frame children size printNl.
  list bounds y printNl.
  frame showBar: true.
  list bounds y printNl
]
