"Application « Historique des évaluations » : vues évaluations / textes / sessions, tri par une
 colonne, filtre, détail, Entrée ouvre un Workspace (une session : son brouillon et la session
 reprise), i insère dans le dernier Workspace, r renomme une session, historique coupé"
Eval [
  | d s ws t h ctrl type ws2 apps rest |
  "détail sans sa première ligne (durée : dépend du temps virtuel)"
  rest := [:x | | ls | ls := x splitLines. 2 to: ls size do: [:i | (ls at: i) displayNl]].
  ctrl := [:c | Key withCtrl: c value].
  type := [:str | str do: [:c | d handleEvent: c value]].
  s := Screen width: 120 height: 34.
  d := Desktop on: s.
  h := EvalHistory on: '/wh'.
  EvalHistory default: h.
  ws := Workspace openIn: d.
  #('3 + 4' '1/0' 'Transcript show: ''bonjour''. 6 * 7' '3 + 4') do: [:x |
    ws editor text: x. d handleEvent: (ctrl value: $d)].
  ws editor text: 'brouillon
de la session'.
  d close: ws window.
  ws := Workspace openIn: d.
  ws editor text: '#(3 1 2) asSortedCollection asArray'.
  d handleEvent: (ctrl value: $p).
  h sync.
  t := EvalHistoryTool openIn: d.
  (d activeApplication == t) printNl.
  t view printNl.
  (t table columns collect: [:c | c title]) printNl.
  (t rows collect: [:e | e text]) printNl.
  t statusText displayNl.
  rest value: t detail text.
  "tri par le texte (colonne 4), puis inverse"
  t table sortBy: 4.
  ((1 to: t table rowCount) collect: [:i | (t table rowAt: i) text]) printNl.
  t table sortBy: 4.
  ((1 to: t table rowCount) collect: [:i | (t table rowAt: i) text]) first printNl.
  "détail d'une erreur et d'une sortie"
  t table sortBy: 1.
  t table moveTo: 1.
  t showDetail.
  rest value: t detail text.
  "textes évalués"
  d handleEvent: (Key withAlt: $2 value).
  t view printNl.
  (t rows collect: [:x | {x text. x count}]) printNl.
  t table sortBy: 2.
  ((1 to: t table rowCount) collect: [:i | (t table rowAt: i) count]) printNl.
  "filtre"
  t window focusView: t filter.
  type value: 'bonj'.
  (t rows collect: [:x | x text]) printNl.
  t filter text: ''.
  t refresh.
  "sessions"
  d handleEvent: (Key withAlt: $3 value).
  (t rows collect: [:x | {x id. x count. x draft}]) printNl.
  t table moveTo: 2.
  t showDetail.
  (t detail text splitLines first: 3) printNl.
  "r : renommer la session choisie"
  t window focusView: t table.
  d handleEvent: $r value.
  d overlay isNil printNl.
  d handleEvent: (ctrl value: $a).
  type value: 'calculs'.
  d handleEvent: Key enter.
  (t rows collect: [:x | x name]) printNl.
  "Entrée : la session rouverte dans un Workspace"
  t table moveTo: (t rows findFirstIndex: [:x | x name = 'calculs']).
  d handleEvent: Key enter.
  ws2 := d activeApplication.
  (ws2 isKindOf: Workspace) printNl.
  ws2 editor text printNl.
  (ws2 session = (t rows detect: [:x | x name = 'calculs']) id) printNl.
  ws2 editor text: '10 + 1'.
  d handleEvent: (ctrl value: $d).
  h sync.
  ((h evalsOf: ws2 session) collect: [:x | x text]) last printNl.
  "i : insérer dans le dernier Workspace"
  d activate: t window.
  d handleEvent: (Key withAlt: $1 value).
  t refresh.
  t table moveTo: (t rows findFirstIndex: [:x | x text = '1/0']).
  t window focusView: t table.
  d handleEvent: $i value.
  ws2 editor text printNl.
  (d activeApplication == ws2) printNl.
  "Entrée sur une évaluation : un Workspace avec son texte"
  d activate: t window.
  apps := d applications size.
  d handleEvent: Key enter.
  {d applications size - apps. d activeApplication editor text} printNl.
  "instance unique"
  (EvalHistoryTool openIn: d) == t.
  ((d applications select: [:a | a isKindOf: EvalHistoryTool]) size) printNl.
  "historique coupé"
  EvalHistory default: nil.
  EvalHistory enabled: false.
  t refresh.
  t rows size printNl.
  t statusText displayNl.
  h close
]
