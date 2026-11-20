"Champs de saisie (LineInput, Input, champ d'une InputBar) : Ctrl-A sélectionne toute l'entrée (la
 frappe la remplace) ; Origine va au début, Ctrl-E à la fin"
Eval [
  | f i b |
  f := LineInput new.
  f text: 'bonjour monde'.
  f handleKey: (Key withCtrl: 97).
  f hasSelection printNl.
  f selectedText printNl.
  f handleKey: 120.
  f text printNl.
  "Origine et Ctrl-E déplacent sans sélectionner"
  f text: 'abc'.
  f handleKey: Key home.
  {f hasSelection. f col} printNl.
  f handleKey: (Key withCtrl: 101).
  {f hasSelection. f col} printNl.
  "Input (composants) et champ d'une barre de saisie"
  i := Input new.
  i text: 'filtre'.
  i handleKey: (Key withCtrl: 97).
  i selectedText printNl.
  b := InputBar new.
  b activate: ''.
  b field text: 'Foo>>bar'.
  b field handleKey: (Key withCtrl: 97).
  b field selectedText printNl
]
