"Historique des évaluations, nettoyage : effacer une évaluation, un texte, une session ; épingler ;
 purger les sessions anciennes non épinglées et les évaluations sans session ; tout effacer ;
 compacter ; fenêtre privée du Workspace ; actions de
 l'application Historique (confirmations)"
Eval [
  | h t s1 s2 s3 rec d sc ws tool ctrl show |
  t := 1794729600 * 1000000.
  h := EvalHistory on: '/hc'.
  h clock: [t := t + 1000000].
  rec := [:sid :txt | h record: ((EvalEntry text: txt) session: sid; yourself)].
  show := [{h sizes. (h textsBy: #text) collect: [:x | {x text. x count}]} printNl].
  s1 := h newSessionNamed: 'un'.
  s2 := h newSessionNamed: 'deux'.
  s3 := h newSessionNamed: 'trois'.
  rec value: s1 value: 'a'. rec value: s1 value: 'b'. rec value: s2 value: 'a'.
  rec value: s2 value: 'c'. rec value: s3 value: 'a'. rec value: nil value: 'z'.
  h sync.
  show value.
  "une évaluation"
  (h removeEval: 2) printNl.
  (h removeEval: 2) printNl.
  ((h evalsOf: s1) collect: [:x | x text]) printNl.
  (h sessionAt: s1) count printNl.
  show value.
  "un texte : toutes ses évaluations"
  (h removeText: ' a ') printNl.
  show value.
  ((h sessions collect: [:x | {x name. x count}])) printNl.
  "une session"
  (h removeSession: s2) printNl.
  (h sessionAt: s2) printNl.
  show value.
  "épingler, purger"
  rec value: s1 value: 'vieux'.
  rec value: s3 value: 'vieux aussi'.
  h sync.
  h pin: s1.
  {(h sessionAt: s1) isPinned. (h sessionAt: s3) isPinned} printNl.
  t := t + (100 * 86400 * 1000000).
  s2 := h newSessionNamed: 'récente'.
  rec value: s2 value: 'neuf'.
  rec value: nil value: 'neuf seul'.
  h sync.
  (h purgeOlderThanDays: 90) printNl.
  (h sessions collect: [:x | x name]) printNl.
  show value.
  h unpin: s1.
  (h purgeOlderThanDays: 90) printNl.
  (h sessions collect: [:x | x name]) printNl.
  "compacter (un autre processus st qui a la base ouverte le ferait refuser : DbError « in use »)"
  (h compact) size printNl.
  show value.
  rec value: s2 value: 'après compactage'.
  h sync.
  ((h evalsOf: s2) collect: [:x | x text]) printNl.
  "tout effacer"
  h clear printNl.
  show value.
  h sessions printNl.
  "Workspace : fenêtre privée"
  ctrl := [:c | Key withCtrl: c value].
  sc := Screen width: 120 height: 34.
  d := Desktop on: sc.
  EvalHistory default: h.
  ws := Workspace openIn: d.
  ws editor text: 'secret := ''motdepasse'''.
  ws togglePrivate.
  ws isPrivate printNl.
  d handleEvent: (ctrl value: $d).
  d close: ws window.
  h sync.
  {h sizes. ws session} printNl.
  ws := Workspace openIn: d.
  ws editor text: '6 * 7'.
  d handleEvent: (ctrl value: $d).
  ws editor text: '7 * 8'.
  d handleEvent: (ctrl value: $d).
  ws togglePrivate.
  ws editor text: 'pas gardé'.
  d handleEvent: (ctrl value: $d).
  d handleEvent: (Key withAlt: $h value).
  ws historyPane title printNl.
  ws togglePrivate.
  h sync.
  ((h evalsOf: ws session) collect: [:x | x text]) printNl.
  "application : épingler (p), effacer (d, confirmation n puis o)"
  tool := EvalHistoryTool openIn: d.
  tool window focusView: tool table.
  d handleEvent: (Key withAlt: $3 value).
  d handleEvent: $p value.
  (h sessionAt: ws session) isPinned printNl.
  tool statusText displayNl.
  d handleEvent: (Key withAlt: $1 value).
  d handleEvent: $d value.
  d handleEvent: $n value.
  tool rows size printNl.
  d handleEvent: Key delete.
  d handleEvent: $o value.
  tool rows size printNl.
  tool statusText displayNl.
  d handleEvent: (Key withAlt: $2 value).
  (tool rows collect: [:x | x text]) printNl.
  tool clearAll.
  d handleEvent: $o value.
  tool rows size printNl.
  tool statusText displayNl.
  EvalHistory default: nil.
  EvalHistory enabled: false.
  h close
]
