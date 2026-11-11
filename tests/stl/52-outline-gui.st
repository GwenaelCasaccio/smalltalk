"Plans dans la GUI : menu contextuel (clic droit, sous-menus), actions par genre de nœud, formulaire
 du détail, liens, aide, souris dans l'arbre, menus qui défilent"
Eval [
  | s d o tool tree type ctrl menu labels names click rclick t m pm row link |
  s := Screen width: 100 height: 30.
  d := Desktop on: s.
  type := [:str | str do: [:ch | d handleEvent: ch value]].
  ctrl := [:ch | d handleEvent: (Key withCtrl: ch value)].
  names := [:entries | (entries collect: [:e | e key]) asArray].
  click := [:x :y | d handleEvent: (MouseEvent encode: 0 action: 0 x: x y: y mods: 0). d handleEvent: (MouseEvent encode: 0 action: 1 x: x y: y mods: 0)].
  rclick := [:x :y | d handleEvent: (MouseEvent encode: 2 action: 0 x: x y: y mods: 0)].
  "entrée du menu ouvert : libellé exact, sinon début du libellé ; Entrée la choisit"
  menu := [:label | | pm2 i |
    pm2 := d overlay.
    i := (1 to: pm2 entries size) detect: [:k | (pm2 entries at: k) key = label] ifNone: [
      (1 to: pm2 entries size) detect: [:k | ((pm2 entries at: k) key indexOfSubstring: label) = 1] ifNone: [0]].
    i = 0 ifTrue: [('absent : ' , label) displayNl] ifFalse: [pm2 select: i. d handleEvent: Key enter]].
  Fs mkdir: '/g'. Fs chdir: '/g'.
  Fs write: '/g/lisez.txt' with: 'texte'.
  o := Outline title: 'GUI' do: [:n1 |
    n1 section: 'Plan' do: [:n2 |
      t := n2 task: 'Tâche A' do: [:n3 | n3 task: 'Sous'].
      n2 checklist: 'Liste' do: [:n3 | n3 item: 'un' checked: false]].
    n1 link: 'vers A' to: t id.
    n1 link: 'fichier' to: 'lisez.txt'.
    n1 code: '1 + 1' language: #smalltalk.
    n1 table: {{'a'. 'b'}. {1. 2}}].
  tool := OutlineTool openIn: d outline: o.
  tree := tool tree.
  labels := [(tree labels collect: [:l | l trimSeparators]) asArray].
  "--- menu de la fenêtre selon le nœud"
  tree selectNode: t.
  (names value: tool menuEntries) printNl.
  (names value: (tool menuEntries detect: [:e | e key = 'État']) value) printNl.
  tree selectNode: (o allNodes detect: [:n | n isCheckItem]).
  ((names value: tool menuEntries) first: 2) printNl.
  tree selectNode: (o allNodes detect: [:n | n isCode]).
  ((names value: tool menuEntries) first: 4) printNl.
  (names value: ((tool menuEntries detect: [:e | e key = 'Langage']) value)) printNl.
  "--- clic droit sur une ligne de l'arbre : la sélectionne et ouvre le menu"
  row := tree absoluteY + 1.
  rclick value: tree absoluteX + 6 value: row.
  tree selectedItem printNl.
  (d overlay isKindOf: PopupMenu) printNl.
  "sous-menu État : ‹ Retour, puis les états"
  menu value: 'État'.
  (names value: d overlay entries) printNl.
  menu value: 'done'.
  d overlay printNl.
  t state printNl.
  tool isModified printNl.
  "Priorité 2 par le menu, puis annuler par le menu"
  rclick value: tree absoluteX + 6 value: row.
  menu value: 'Priorité'. menu value: '2'.
  t priority printNl.
  rclick value: tree absoluteX + 6 value: row.
  menu value: 'Annuler'.
  t priority printNl.
  "‹ Retour (et ←) reviennent au menu"
  rclick value: tree absoluteX + 6 value: row.
  menu value: 'Déplacer'.
  (names value: d overlay entries) printNl.
  menu value: '‹ Retour'.
  ((names value: d overlay entries) first: 2) printNl.
  menu value: 'Ajouter après'.
  d handleEvent: Key left.
  ((names value: d overlay entries) first: 2) printNl.
  d handleEvent: Key escape.
  d overlay printNl.
  "Ajouter après ▸ tâche : titre demandé ; Ajouter dans ▸ : comme enfant"
  rclick value: tree absoluteX + 6 value: row.
  menu value: 'Ajouter après'.
  (names value: d overlay entries) printNl.
  menu value: 'tâche'.
  type value: 'Tache B'. d handleEvent: Key enter.
  tree selectedItem title printNl.
  (tree selectedItem parent title) printNl.
  tree selectNode: t.
  rclick value: tree absoluteX + 6 value: row.
  menu value: 'Ajouter dans'. menu value: 'note'.
  (tree selectedItem parent == t) printNl.
  (tool window focusView == tool detail) printNl.
  tool window focusView: tree.
  "--- formulaire du détail d'une tâche : Entrée focalise, Entrée sur un champ = son action"
  tree selectNode: t.
  d handleEvent: Key enter.
  (tool window focusView isKindOf: FieldView) printNl.
  (tool detail labels collect: [:l | l trimSeparators]) asArray printNl.
  d handleEvent: Key down.
  d handleEvent: Key enter.
  t state printNl.
  (tool window focusView isKindOf: FieldView) printNl.
  tool detail selection printNl.
  d handleEvent: Key down. d handleEvent: Key enter.
  t priority printNl.
  d handleEvent: Key down. d handleEvent: Key enter.
  type value: '2026-12-24'. d handleEvent: Key enter.
  t due printNl.
  "les raccourcis de l'arbre valent aussi dans le formulaire"
  type value: ' '.
  t state printNl.
  "case : Entrée sur « Cochée »"
  tool window focusView: tree.
  tree selectNode: (o allNodes detect: [:n | n isCheckItem]).
  d handleEvent: Key enter.
  d handleEvent: Key down. d handleEvent: Key enter.
  (o allNodes detect: [:n | n isCheckItem]) isChecked printNl.
  "--- liens : cible interne sélectionnée, fichier ouvert"
  tool window focusView: tree.
  link := o allNodes detect: [:n | n isLink and: [n isInternal]].
  tree selectNode: link.
  (tool detail labels collect: [:l | l trimSeparators]) asArray printNl.
  rclick value: tree absoluteX + 6 value: tree absoluteY + (tree rowOf: link) - 1.
  menu value: 'Aller à la cible'.
  (tree selectedItem == t) printNl.
  tree selectNode: (o allNodes detect: [:n | n isLink and: [n isFile]]).
  tool followLink.
  d windows last title printNl.
  d close: d windows last.
  "--- souris : clic sur ▾ plie, clic sur ▸ déplie"
  d activate: tool window.
  tree selectNode: o children first.
  labels value size printNl.
  click value: tree absoluteX value: tree absoluteY + (tree rowOf: o children first) - 1.
  labels value size printNl.
  (tree isFolded: o children first) printNl.
  click value: tree absoluteX value: tree absoluteY + (tree rowOf: o children first) - 1.
  labels value size printNl.
  "--- grille focalisée : actions du tableau en tête du menu"
  tree selectNode: (o allNodes detect: [:n | n isTable]).
  d handleEvent: Key enter.
  ((names value: tool menuEntries) first: 3) printNl.
  (tool menuEntries detect: [:e | e key = 'Ligne dessous (o)']) value value.
  (o allNodes detect: [:n | n isTable]) height printNl.
  "--- aide : générée depuis la keymap (une liaison ajoutée y apparaît)"
  OutlineTool bind: $! value to: #moveDown.
  OutlineTool label: 'descendre (test)' for: #moveDown.
  tool window focusView: tree.
  type value: '?'.
  d windows last title printNl.
  ((d windows last focusView text splitLines) select: [:l | (l indexOfSubstring: '!') > 0 or: [(l indexOfSubstring: 'Espace') > 0 or: [(l indexOfSubstring: 'Ctrl-Z') > 0]]]) do: [:l | l displayNl].
  ((d windows last focusView text splitLines) detect: [:l | (l indexOfSubstring: 'tableau') > 0]) displayNl.
  OutlineTool unbind: $! value.
  OutlineTool label: 'descendre' for: #moveDown.
  d close: d windows last.
  "--- menu plus haut que l'écran : il défile"
  s := Screen width: 40 height: 8.
  d := Desktop on: s.
  pm := PopupMenu entries: ((1 to: 20) collect: [:i | ('entrée ' , i printString) -> [i]]).
  pm fitAtX: 0 y: 0 in: (Rect x: 0 y: 0 width: 40 height: 8).
  pm bounds height printNl.
  pm visibleRows printNl.
  pm handleKey: Key end.
  pm selection printNl.
  m := (Screen width: 40 height: 8).
  pm drawOnScreen: m.
  (m lines collect: [:l | l trimSeparators]) do: [:l | l displayNl]
]
