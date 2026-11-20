"Saisie de la discussion (ChatInput) : Entrée envoie ; Alt-Entrée, Ctrl-Entrée, Ctrl-J et
 Maj-Entrée passent à la ligne (annulable) ; un message de plusieurs lignes est envoyé entier"
Eval [
  | i sent typ |
  sent := OrderedCollection new.
  i := ChatInput new.
  i onSend: [:t | sent add: t].
  typ := [:s | s do: [:c | i handleKey: c value]].
  typ value: 'un'.
  i handleKey: (Key withAlt: Key enter).
  typ value: 'deux'.
  i handleKey: (Key withCtrl: Key enter).
  typ value: 'trois'.
  i handleKey: (Key withCtrl: 106).
  typ value: 'quatre'.
  i handleKey: (Key withShift: Key enter).
  typ value: 'cinq'.
  i lineCount printNl.
  sent size printNl.
  "annuler le dernier saut de ligne (et la frappe qui suit)"
  i handleKey: (Key withCtrl: 122).
  i handleKey: (Key withCtrl: 122).
  i lineCount printNl.
  i handleKey: (Key withCtrl: 121).
  i handleKey: (Key withCtrl: 121).
  i handleKey: Key enter.
  sent first printNl.
  i text printNl
]
