"Workspace : volet de l'historique (Alt-H) — évaluations de la session, la plus récente d'abord,
 marques d'issue, filtre ; Entrée insère le texte dans l'éditeur, Alt-Entrée le réévalue (sortie,
 nouvelle entrée), Ctrl-T montre les textes de toutes les sessions (×n) ; volets des variables et de
 l'historique ensemble ou seuls"
Eval [
  | d s ws ws2 h ctrl list type |
  ctrl := [:c | Key withCtrl: c value].
  type := [:str | str do: [:c | d handleEvent: c value]].
  s := Screen width: 110 height: 26.
  d := Desktop on: s.
  h := EvalHistory on: '/wh'.
  EvalHistory default: h.
  ws2 := Workspace openIn: d.
  ws2 editor text: '100 factorial printString size'.
  d handleEvent: (ctrl value: $d).
  ws2 editor text: '3 + 4'.
  d handleEvent: (ctrl value: $d).
  d close: ws2 window.
  ws := Workspace openIn: d.
  {ws showsVariablesPane. ws showsHistoryPane} printNl.
  d handleEvent: (Key withAlt: $h value).
  {ws showsVariablesPane. ws showsHistoryPane} printNl.
  list := ws historyPane list.
  (ws window focusView == list) printNl.
  ws historyPane title printNl.
  #('3 + 4' '1/0' 'wpA := 10' 'Transcript show: ''x''') do: [:t |
    ws editor text: t.
    d handleEvent: (ctrl value: $d)].
  ws historyPane title printNl.
  list labels do: [:l | l displayNl].
  "filtre"
  ws window focusView: ws historyPane filter.
  type value: 'wp'.
  list labels printNl.
  ws historyPane filter text: ''.
  ws refreshHistory.
  "Entrée insère, sur une ligne à elle"
  ws editor text: 'x := 1'.
  ws editor row: 0 col: 0.
  ws window focusView: list.
  list selection: 2.
  d handleEvent: Key enter.
  ws editor text printNl.
  (ws window focusView == ws editor) printNl.
  "Alt-Entrée réévalue sans changer l'éditeur"
  ws window focusView: list.
  list selection: 2.
  d handleEvent: (Key withAlt: Key enter).
  ws editor text printNl.
  ws output text lines last printNl.
  list labels first displayNl.
  list items size printNl.
  "toutes les sessions"
  ws window focusView: list.
  d handleEvent: (ctrl value: $t).
  ws showsAllHistory printNl.
  ws historyPane title printNl.
  list labels do: [:l | l displayNl].
  d draw.
  (s lines copyFrom: 1 to: 14) do: [:l | l displayNl].
  ((s lines detect: [:l | (l indexOfSubstring: '│Historique') > 0] ifNone: [nil]) notNil) printNl.
  ((s lines detect: [:l | (l indexOfSubstring: 'Variables (') > 0] ifNone: [nil]) notNil) printNl.
  "variables masquées : l'historique seul"
  d handleEvent: (Key withAlt: $v value).
  d draw.
  {ws showsVariablesPane. ws showsHistoryPane} printNl.
  ((s lines detect: [:l | (l indexOfSubstring: 'Variables (') > 0] ifNone: [nil]) isNil) printNl.
  ((s lines detect: [:l | (l indexOfSubstring: '│Historique') > 0] ifNone: [nil]) notNil) printNl.
  d handleEvent: (Key withAlt: $h value).
  {ws showsVariablesPane. ws showsHistoryPane} printNl.
  (ws window focusView == ws editor) printNl.
  "historique coupé"
  EvalHistory default: nil.
  EvalHistory enabled: false.
  ws history: nil.
  d handleEvent: (Key withAlt: $h value).
  ws historyPane title printNl.
  h close
]
