"Outil Plans sur une base (étape 3) : chaque modification est une transaction (relue après
 réouverture), annuler / rétablir aussi, frappe dans une note regroupée en une transaction validée
 au changement de sélection, plan jamais « modifié », conflit avec une autre session (modification
 annulée, plan relu), déplacement vers une autre base, menu des bases, lien entre plans suivi"
Eval [
  | reg a b o k s d tool task note c0 sem other typeIn o2 k2 lk t2 |
  PlanBases path: '/reg/bases'.
  reg := PlanBases current.
  a := reg create: 'travail' in: '/plans/travail'.
  b := reg create: 'perso' in: '/plans/perso'.
  o := Outline title: 'Projet' do: [:p |
    p section: 'Préparer' do: [:x | x task: 'écrire'. x note: 'texte'].
    p task: 'livrer'].
  k := a add: o.
  typeIn := [:str | (Utf8 decode: str) do: [:ch | d handleEvent: ch]].
  s := Screen width: 120 height: 30.
  d := Desktop on: s.
  tool := OutlineTool openIn: d base: a number: k.
  tool base name printNl.
  tool number printNl.
  tool pathString printNl.
  tool window title printNl.
  (OutlineTool toolFor: a number: k in: d) == tool.
  ((OutlineTool toolFor: a number: k in: d) == tool) printNl.
  "--- une modification = une transaction"
  c0 := a db lastCommit.
  task := tool outline tasks first.
  tool tree selectNode: task.
  tool cycle.
  task state printNl.
  (a db lastCommit - c0) printNl.
  tool run: (task editSet: #due: get: #due to: (Date year: 2026 month: 12 day: 1)).
  tool insertKind: $t.
  typeIn value: 'nouvelle'.
  d handleEvent: Key enter.
  (a db lastCommit - c0) printNl.
  (tool outline tasks collect: [:x | x title]) asArray printNl.
  (tool outline allNodes allSatisfy: [:n | n == tool outline or: [n rawId notNil]]) printNl.
  tool isModified printNl.
  (tool window title includes: $*) printNl.
  "--- annuler / rétablir : aussi des transactions"
  tool undo.
  (tool outline tasks size) printNl.
  tool redo.
  (tool outline tasks size) printNl.
  (a db lastCommit - c0) printNl.
  "--- frappe dans une note : une seule transaction, validée au changement de sélection"
  note := tool outline allNodes detect: [:n | n isNote].
  tool tree selectNode: note.
  tool showDetail: note.
  tool window focusView: tool detail.
  c0 := a db lastCommit.
  typeIn value: ' modifié'.
  tool isTextPending printNl.
  note text printNl.
  (a db lastCommit - c0) printNl.
  tool tree selectNode: task.
  tool isTextPending printNl.
  (a db lastCommit - c0) printNl.
  "Ctrl-S : la frappe en cours est validée"
  tool tree selectNode: note.
  tool window focusView: tool detail.
  typeIn value: '!'.
  tool save.
  tool isTextPending printNl.
  (a db lastCommit - c0) printNl.
  "--- relu après fermeture et réouverture de la base"
  d close: tool window.
  reg closeAll.
  PlanBases path: '/reg/bases'.
  reg := PlanBases current.
  a := reg named: 'travail'.
  o2 := a outlineAt: k.
  (o2 tasks collect: [:x | x title -> x state]) asArray printNl.
  o2 tasks first due printNl.
  (o2 allNodes detect: [:n | n isNote]) text printNl.
  "--- une autre session (autre processus) change une tâche : la modification suivante de l'outil
   part de son état (chaque transaction commence par relire la base)"
  tool := OutlineTool openIn: d base: a number: k.
  task := tool outline tasks first.
  sem := Semaphore new.
  other := [a db transaction: [(a outlineAt: k) tasks first title: 'changé ailleurs']. sem signal] fork.
  sem wait.
  task title printNl.
  tool tree selectNode: task.
  tool cycle.
  task title printNl.
  task state printNl.
  "--- conflit : la note change ailleurs pendant une frappe ; la frappe est annulée, le plan relu"
  note := tool outline allNodes detect: [:n | n isNote].
  tool tree selectNode: note.
  tool window focusView: tool detail.
  typeIn value: 'ici '.
  tool isTextPending printNl.
  other := [a db transaction: [((a outlineAt: k) allNodes detect: [:n | n isNote]) text: 'texte d''ailleurs']. sem signal] fork.
  sem wait.
  tool save.
  tool isTextPending printNl.
  note text printNl.
  ((a outlineAt: k) allNodes detect: [:n | n isNote]) text printNl.
  tool tree selectNode: task.
  tool run: (task editSet: #rename: get: #title to: 'après le conflit').
  (a outlineAt: k) tasks first title printNl.
  "--- menu des bases (Ctrl-O) et déplacement vers une autre base"
  b := reg named: 'perso'.
  (tool openEntries collect: [:e | e key]) printNl.
  ((tool openEntries first value) collect: [:e | e key]) printNl.
  tool moveTo: b.
  tool base name printNl.
  a size printNl.
  b size printNl.
  tool pathString printNl.
  (tool outline tasks collect: [:x | x title]) asArray printNl.
  tool tree selectNode: tool outline tasks first.
  tool cycle.
  k2 := b numberOf: tool outline.
  b close.
  b := reg named: 'perso'.
  ((b outlineAt: k2) tasks collect: [:x | x state]) asArray printNl.
  d close: tool window.
  "--- lien entre plans : l'outil du plan visé s'ouvre sur le nœud"
  o := Outline title: 'Index'.
  k := a add: o.
  t2 := (b outlineAt: k2) tasks last.
  lk := Link toNode: t2 inBase: b label: 'vers perso'.
  a db transaction: [o add: lk].
  tool := OutlineTool openIn: d base: a number: k.
  tool tree selectNode: tool outline children first.
  tool showDetail: tool outline children first.
  tool outline children first outlineDetail printNl.
  tool followLink.
  t2 := OutlineTool toolFor: b number: k2 in: d.
  t2 notNil printNl.
  t2 selectedNode title printNl.
  (OutlineTool openTools size) printNl.
  reg closeAll.
  'fin' printNl
]
