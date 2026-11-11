"Plans : modifications annulables (modèle et outil au clavier)"
Eval [
  | o a b c h e s d tool tree type ctrl shift labels before |
  "--- modèle : chaque opération rend une modification, exécutée par l'historique"
  o := Outline title: 'm' do: [:n1 |
    a := n1 task: 'a'.
    b := n1 task: 'b'.
    c := n1 task: 'c'].
  h := OutlineHistory new.
  before := o dslString.
  h version printNl.
  (o children collect: [:x | x title]) asArray printNl.
  h run: c editMoveUp.
  (o children collect: [:x | x title]) asArray printNl.
  h run: a editMoveDown.
  (o children collect: [:x | x title]) asArray printNl.
  "aux bornes : impossible (nil)"
  c editMoveUp printNl.
  b editMoveDown printNl.
  c editDemote printNl.
  "devient enfant du frère précédent, puis remonte"
  h run: a editDemote.
  (o children collect: [:x | x title]) asArray printNl.
  (a parent == c) printNl.
  c editPromote printNl.
  h run: a editPromote.
  (a parent == o) printNl.
  a index printNl.
  b editPromote printNl.
  "état, priorité, case"
  h run: b editAdvance.
  b state printNl.
  h run: b editCyclePriority. h run: b editCyclePriority. h run: b editCyclePriority. h run: b editCyclePriority.
  b priority printNl.
  h run: b editCyclePriority.
  b priority printNl.
  "insertion, suppression"
  e := h run: (b editInsertAfter: (Note text: 'n')).
  (o children collect: [:x | x kind]) asArray printNl.
  h run: b editRemove.
  (o children collect: [:x | x title]) asArray printNl.
  h size printNl.
  "tout annuler : retour à l'état d'origine, version 0 ; tout rétablir"
  [h canUndo] whileTrue: [h undo].
  (o dslString = before) printNl.
  h version printNl.
  b rawState printNl.
  [h canRedo] whileTrue: [h redo].
  (o children collect: [:x | x title]) asArray printNl.
  "une nouvelle modification vide le rétablissement"
  h undo. h canRedo printNl.
  h run: (o editSet: #title: get: #title to: 'renommé').
  h canRedo printNl.
  o title printNl.
  h undo. o title printNl.
  "--- outil au clavier (texte tapé en ASCII : l'aide envoie des octets, pas des caractères)"
  s := Screen width: 100 height: 30.
  d := Desktop on: s.
  type := [:str | str do: [:ch | d handleEvent: ch value]].
  ctrl := [:ch | d handleEvent: (Key withCtrl: ch value)].
  shift := [:k | d handleEvent: (Key withShift: k)].
  labels := [(tool tree labels collect: [:l | l trimSeparators]) asArray].
  Fs mkdir: '/p'. Fs chdir: '/p'.
  tool := OutlineTool openIn: d file: 'plan.st'.
  tree := tool tree.
  "plan vide : t ajoute une tâche (titre demandé)"
  type value: 't'.
  type value: 'Ecrire'.
  d handleEvent: Key enter.
  labels value printNl.
  tool isModified printNl.
  type value: 't'. type value: 'Relire'. d handleEvent: Key enter.
  type value: 's'. type value: 'Annexes'. d handleEvent: Key enter.
  "majuscule : enfant de la sélection"
  type value: 'T'. type value: 'Sources'. d handleEvent: Key enter.
  labels value printNl.
  "Échap annule l'ajout"
  type value: 't'. d handleEvent: Key escape.
  labels value size printNl.
  "état (Espace), priorité (p), échéance (e), étiquettes (:)"
  tree selectNode: tool outline children first.
  type value: ' '.
  type value: 'pp'.
  type value: 'e'. type value: '2026-12-01'. d handleEvent: Key enter.
  type value: ':'. type value: 'vm doc'. d handleEvent: Key enter.
  labels value first printNl.
  type value: 'e'. type value: '2026-13-01'. d handleEvent: Key enter.
  d message printNl.
  "déplacements : Maj-↓, Maj-→ (sous Relire), Maj-←"
  shift value: Key down.
  labels value printNl.
  tree selectedItem title printNl.
  shift value: Key right.
  labels value printNl.
  (tree selectedItem parent title) printNl.
  shift value: Key left.
  labels value printNl.
  "liste et cases : i sur la liste ajoute une case enfant ; Espace coche"
  type value: 'c'. type value: 'Courses'. d handleEvent: Key enter.
  type value: 'i'. type value: 'lait'. d handleEvent: Key enter.
  type value: 'i'. type value: 'pain'. d handleEvent: Key enter.
  type value: ' '.
  labels value printNl.
  "note : texte édité dans le détail (le focus y passe)"
  tree selectNode: tool outline children first.
  type value: 'n'.
  (tool window focusView == tool detail) printNl.
  type value: 'Idee'.
  tool tree selectedItem text printNl.
  tool window focusView: tree.
  "suppression, annulation, rétablissement"
  tree selectNode: (tool outline allNodes detect: [:x | x title = 'Annexes']).
  type value: 'd'.
  labels value printNl.
  ctrl value: $z.
  labels value printNl.
  tree selectedItem title printNl.
  ctrl value: $y.
  labels value printNl.
  "annuler jusqu'au plan vide : non modifié sauf le texte de la note (hors historique)"
  [tool history canUndo] whileTrue: [ctrl value: $z].
  labels value printNl.
  ctrl value: $z.
  d message printNl.
  "rétablir tout puis enregistrer : non modifié ; annuler une étape : modifié ; rétablir : non"
  [tool history canRedo] whileTrue: [ctrl value: $y].
  ctrl value: $s.
  tool isModified printNl.
  ctrl value: $z.
  tool isModified printNl.
  ctrl value: $y.
  tool isModified printNl.
  ((Outline load: '/p/plan.st') dslString = tool outline dslString) printNl.
  "renommer (Ctrl-R) : annulable"
  tree selectNode: (tool outline allNodes detect: [:x | x title = 'Relire']).
  ctrl value: $r. type value: 'Relecture'. d handleEvent: Key enter.
  tree selectedItem title printNl.
  ctrl value: $z.
  tree selectedItem title printNl.
  "impossible : message"
  tree selectNode: tool outline children first.
  shift value: Key up.
  d message printNl.
  "keymap extensible"
  OutlineTool bind: $! value to: #moveDown.
  type value: '!'.
  labels value printNl.
  OutlineTool unbind: $! value.
  OutlineTool addNodeKind: $q label: 'question' maker: [Task title: '' ].
  type value: 'q'. type value: 'Pourquoi ?'. d handleEvent: Key enter.
  tree selectedItem title printNl.
  "le texte de la note se modifie dans son éditeur : Ctrl-Z y annule la frappe"
  tree selectNode: (tool outline allNodes detect: [:x | x isNote]).
  d handleEvent: Key enter.
  type value: 'X'.
  tool tree selectedItem text printNl.
  ctrl value: $z.
  tool tree selectedItem text printNl
]
