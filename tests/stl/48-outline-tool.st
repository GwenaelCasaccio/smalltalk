"Outil d'arbre : affichage, pliage, navigation, détail, renommage, édition d'une note, fichiers"
Eval [
  | s d tool tree o nl type ctrl shot lines t |
  nl := String with: (Character value: 10).
  s := Screen width: 80 height: 20.
  d := Desktop on: s.
  type := [:str | str do: [:ch | d handleEvent: ch value]].
  ctrl := [:ch | d handleEvent: (Key withCtrl: ch value)].
  "lignes de l'écran contenant du texte, sans les blancs de fin"
  shot := [d draw. (s lines collect: [:l | l trimSeparators]) reject: [:l | l isEmpty]].
  Fs mkdir: '/p'.
  Fs chdir: '/p'.
  o := Outline title: 'Projet' do: [:n1 |
    n1 section: 'Plan' do: [:n2 |
      t := n2 task: 'Étape 1' do: [:n3 | n3 state: #done; priority: 1; tags: #(#vm)].
      n2 task: 'Étape 2' do: [:n3 |
        n3 due: (Date year: 2026 month: 11 day: 14).
        n3 task: 'Sous-tâche']].
    n1 note: 'Idées
deuxième ligne'.
    n1 checklist: 'Courses' do: [:n2 | n2 item: 'lait' checked: true. n2 item: 'pain' checked: false].
    n1 table: {{'banc'. 'avant'}. {'loop'. 1280}}.
    n1 code: '3 + 4' language: #smalltalk do: [:n2 | n2 result: '7'].
    n1 link: 'voir étape 1' to: t id].
  o saveTo: '/p/projet.st'.

  tool := OutlineTool openIn: d file: 'projet.st'.
  tree := tool tree.
  "l'outil a relu le fichier : ses nœuds sont d'autres objets"
  (tool outline == o) printNl.
  o := tool outline.
  t := o tasks first.
  tool window title printNl.
  tool isModified printNl.
  (tree labels collect: [:l | l trimSeparators]) do: [:l | l displayNl].
  tree selectedItem printNl.
  "le détail suit la sélection (formulaire : une ligne par champ)"
  (tool detail labels first trimSeparators) printNl.
  "--- pliage : Tab sur la section, ← / →"
  d handleEvent: Key tab.
  tree labels size printNl.
  (tree labels first) displayNl.
  d handleEvent: Key right.
  tree labels size printNl.
  d handleEvent: Key right.
  tree selectedItem printNl.
  d handleEvent: Key down.
  d handleEvent: Key right.
  tree selectedItem printNl.
  d handleEvent: Key left.
  tree selectedItem printNl.
  d handleEvent: Key left.
  tree labels size printNl.
  d handleEvent: Key left.
  tree selectedItem printNl.
  "Maj-Tab : un nœud est plié, donc tout déplier ; puis tout plier ; puis tout déplier"
  d handleEvent: (Key withShift: Key tab).
  tree labels size printNl.
  d handleEvent: (Key withShift: Key tab).
  tree labels size printNl.
  tree foldedNodes size printNl.
  d handleEvent: (Key withShift: Key tab).
  tree labels size printNl.
  "--- détail d'une tâche, d'un tableau, d'un lien"
  tree selectNode: (o tasks at: 2).
  tool detail labels do: [:l | l trimSeparators displayNl].
  tree selectNode: (o allNodes detect: [:n | n isTable]).
  "un tableau a sa grille (TableView) ; sa description reste outlineDetail"
  (tool detail isKindOf: TableView) printNl.
  tool detail table outlineDetail displayNl.
  tree selectNode: (o allNodes detect: [:n | n isLink]).
  tool detail labels do: [:l | l trimSeparators displayNl].
  "--- renommer (Ctrl-R) : modifié"
  tree selectNode: t.
  ctrl value: $r.
  "l'invite pré-sélectionne le titre : taper le remplace"
  type value: 'Premier pas'.
  d handleEvent: Key enter.
  t title printNl.
  (tree labels at: (tree rowOf: t)) trimSeparators displayNl.
  tool window title printNl.
  "une note ne se renomme pas : Entrée donne le focus à son texte, la frappe le modifie"
  tree selectNode: (o allNodes detect: [:n | n isNote]).
  ctrl value: $r.
  d message printNl.
  d handleEvent: Key enter.
  (tool window focusView == tool detail) printNl.
  type value: 'Nouvelles '.
  (o allNodes detect: [:n | n isNote]) text printNl.
  (tree labels at: tree selection) trimSeparators displayNl.
  "--- enregistrer, relire"
  ctrl value: $s.
  tool isModified printNl.
  d message printNl.
  ((Outline load: '/p/projet.st') dslString = o dslString) printNl.
  ((Outline load: '/p/projet.st') tasks first title) printNl.
  "--- écran : arbre | détail, ligne d'état"
  tool window focusView: tree.
  tree selectNode: (o tasks at: 2).
  lines := shot value.
  (lines anySatisfy: [:l | (l indexOfSubstring: '▾ [todo] Étape 2 <2') > 0]) printNl.
  (lines anySatisfy: [:l | (l indexOfSubstring: '/p/projet.st') > 0 and: [(l indexOfSubstring: '11 nœuds [2/5]') > 0]]) printNl.
  "--- fichier absent : plan vide nommé d'après le fichier ; fermeture d'un plan modifié"
  tool := OutlineTool openIn: d file: 'neuf.st'.
  tool outline title printNl.
  tool tree labels size printNl.
  tool detail text printNl.
  d message printNl.
  tool outline task: 'à faire'.
  tool tree refresh.
  tool markDirty.
  d close: tool window.
  (d windows includes: tool window) printNl.
  d handleEvent: $o value.
  (d windows includes: tool window) printNl.
  ((Outline load: '/p/neuf.st') tasks collect: [:x | x title]) printNl.
  "--- fichier invalide : message, rien n'est changé"
  Fs write: '/p/mauvais.st' with: '3 + 4'.
  tool := OutlineTool openIn: d file: 'mauvais.st'.
  d message printNl.
  tool path printNl.
  "--- source"
  tool := OutlineTool openIn: d outline: o.
  tool showSource.
  (d windows last title) printNl
]
