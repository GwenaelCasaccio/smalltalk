"Workspace et historique des évaluations : une session par fenêtre, créée à la première évaluation ;
 chaque Do it / Print it / Inspect it noté (genre, issue, résultat, classe, sortie) ; brouillon gardé
 après une évaluation et à la fermeture ; fenêtre sans évaluation ni texte : pas de session ;
 historique coupé : rien n'est gardé ; session reprise"
Eval [
  | d s ws ws2 h ctrl es e |
  ctrl := [:c | Key withCtrl: c value].
  s := Screen width: 100 height: 26.
  d := Desktop on: s.
  h := EvalHistory on: '/wh'.
  EvalHistory default: h.
  EvalHistory enabled printNl.
  "fenêtre ouverte puis fermée sans rien : pas de session"
  ws := Workspace openIn: d.
  d close: ws window.
  h sync.
  h sessions size printNl.
  ws := Workspace openIn: d.
  ws session printNl.
  ws editor text: '3 + 4'.
  ws editor row: 0 col: 0.
  d handleEvent: (ctrl value: $p).
  ws editor text displayNl.
  ws editor text: 'Transcript show: ''bonjour''. 6 * 7'.
  d handleEvent: (ctrl value: $d).
  ws editor text: '1/0'.
  d handleEvent: (ctrl value: $d).
  ws editor text: '#(1 2) size'.
  d handleEvent: (ctrl value: $o).
  h sync.
  ws session printNl.
  es := h evalsOf: ws session.
  (es collect: [:x | {x text. x kind. x status. x result. x resultClass}]) do: [:x | x printNl].
  (es at: 2) output printNl.
  (es allSatisfy: [:x | x micros >= 0]) printNl.
  (h sessionAt: ws session) draft printNl.
  "brouillon à la fermeture"
  ws editor text: 'brouillon
en cours'.
  d close: ws window.
  h sync.
  (h sessionAt: ws session) draft printNl.
  (h sessionAt: ws session) count printNl.
  "une autre fenêtre : sa propre session"
  ws2 := Workspace openIn: d.
  ws2 editor text: '10 factorial'.
  d handleEvent: (ctrl value: $p).
  h sync.
  {ws2 session. (h evalsOf: ws2 session) size} printNl.
  (h textsBy: #count) first printNl.
  "historique coupé par l'action du menu"
  ws2 toggleHistory.
  EvalHistory enabled printNl.
  ws2 editor text: '99 printString'.
  d handleEvent: (ctrl value: $d).
  ws2 toggleHistory.
  h sync.
  (h evalsOf: ws2 session) size printNl.
  "session reprise"
  ws2 := Workspace openIn: d.
  ws2 session: ws session.
  ws2 editor text: '2 + 3'.
  d handleEvent: (ctrl value: $d).
  h sync.
  ((h evalsOf: ws session) collect: [:x | x text]) printNl.
  ((h evalsOf: ws session) last status) printNl.
  h sessions size printNl.
  EvalHistory default: nil.
  EvalHistory enabled: false
]
