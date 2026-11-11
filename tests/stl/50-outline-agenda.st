"Plans : échéances, requêtes, agenda (plans et fichiers), commande agenda, pipes, outil d'agenda.
 Aujourd'hui (MemFs) : 2026-11-11"
Eval [
  | today day o a b c q ag d s tool atool list lines labels |
  today := Date today.
  today printNl.
  day := [:n | today + n].
  "--- échéances"
  a := Task title: 'en retard'. a due: (day value: -2).
  b := Task title: 'aujourd''hui'. b due: today.
  (a daysLeftFrom: today) printNl.
  (a isOverdueOn: today) printNl.
  a complete. (a isOverdueOn: today) printNl. a state: #todo.
  (b isDueOn: today) printNl. b isDueToday printNl.
  (b isDueWithin: 0 from: today) printNl.
  ((Task title: 'x') daysLeft) printNl.
  ((Task title: 'x') dueKey > (b dueKey)) printNl.
  "--- plans de test"
  o := Outline title: 'Projet' do: [:n1 |
    n1 section: 'Code' do: [:n2 |
      n2 task: 'Corriger le bug' do: [:n3 | n3 due: (day value: -3); priority: 1; tags: #(#vm)].
      n2 task: 'Écrire les tests' do: [:n3 | n3 due: today; tags: #(#vm #test)].
      n2 task: 'Relire' do: [:n3 | n3 due: (day value: 2)].
      n2 task: 'Publier' do: [:n3 | n3 due: (day value: 10)]].
    n1 task: 'Idées' do: [:n2 | n2 priority: 2].
    n1 task: 'Ancien' do: [:n2 | n2 state: #done; due: (day value: -1); tags: #(#vm)]].
  "--- requêtes"
  ((OutlineQuery open on: o) collect: [:t | t title]) asArray printNl.
  ((OutlineQuery overdue on: o) collect: [:t | t title]) asArray printNl.
  ((OutlineQuery dueToday on: o) collect: [:t | t title]) asArray printNl.
  (((OutlineQuery dueWithin: 7) on: o) collect: [:t | t title]) asArray printNl.
  q := (OutlineQuery tagged: #vm) & OutlineQuery open.
  q printNl.
  ((q on: o) collect: [:t | t title]) asArray printNl.
  (((OutlineQuery tagged: #test) | (OutlineQuery priorityAtMost: 1)) on: o) size printNl.
  ((OutlineQuery done not & OutlineQuery undated) on: o) first title printNl.
  (((OutlineQuery titleIncludes: 'Re') on: o) collect: [:t | t title]) asArray printNl.
  ((OutlineQuery where: [:t | t title size > 10]) on: o) size printNl.
  "--- agenda d'un plan"
  ag := Agenda on: o.
  ag printNl.
  ag today printNl.
  (ag overdue collect: [:e | e title]) printNl.
  (ag dueToday collect: [:e | e title]) printNl.
  ((ag upcoming: 7) collect: [:e | e title]) printNl.
  (ag open collect: [:e | e title]) printNl.
  (ag undated collect: [:e | e title]) asArray printNl.
  ag tags printNl.
  ((ag byDate: ag open) collect: [:x | x key isoString -> x value size]) printNl.
  ag open first printNl.
  "jour de référence"
  ag today: (day value: 5).
  (ag overdue collect: [:e | e title]) printNl.
  "--- fichiers : seuls les plans sont évalués"
  Fs mkdir: '/notes'. Fs chdir: '/notes'.
  o saveTo: '/notes/projet.st'.
  (Outline title: 'Maison' do: [:n1 | n1 task: 'Courses' do: [:n2 | n2 due: today]]) saveTo: '/notes/maison.st'.
  Fs write: '/notes/piege.st' with: '''EVALUE'' displayNl. Outline title: ''x'''.
  Fs write: '/notes/casse.st' with: 'Outline title: ''x'' do: [:n1 | n1 task: ]'.
  Fs write: '/notes/lisezmoi.txt' with: 'Outline title: ''txt'''.
  Fs mkdir: '/notes/sous.st'.
  ag := Agenda directory: '.'.
  ag outlines size printNl.
  ((ag outlines collect: [:x | x title]) asArray) printNl.
  ag open size printNl.
  ag dueToday printNl.
  (Agenda files: #('maison.st' 'absent.st')) size printNl.
  "--- commande agenda et pipes"
  agenda printNl.
  agenda size printNl.
  agenda overdue printNl.
  agenda today printNl.
  (agenda week collect: [:e | e title]) printNl.
  (agenda tagged: #test) printNl.
  ((agenda ==> where: [:e | e priority = 1]) collect: [:e | e title]) printNl.
  ((agenda all ==> where: [:e | e isComplete]) collect: [:e | e title]) printNl.
  ((agenda ==> sortBy: [:e | e priorityKey] ==> first: 2) collect: [:e | e title]) printNl.
  (agenda ==> count) printNl.
  ((agenda in: '/notes') size) printNl.
  ((agenda file: 'maison.st') collect: [:e | e source]) printNl.
  agenda help displayNl.
  "--- outil d'agenda"
  s := Screen width: 100 height: 30.
  d := Desktop on: s.
  atool := AgendaTool openIn: d directory: '/notes'.
  list := atool list.
  labels := [(list labels collect: [:l | l trimSeparators]) asArray].
  atool window title printNl.
  labels value do: [:l | l displayNl].
  list selectedItem title printNl.
  atool viewLabels printNl.
  d handleEvent: $2 value.
  atool viewLabels printNl.
  labels value do: [:l | l displayNl].
  d handleEvent: $3 value.
  labels value printNl.
  d handleEvent: $4 value.
  labels value printNl.
  d handleEvent: $9 value.
  atool viewLabels printNl.
  "Espace : état suivant, enregistré dans le fichier (plan non ouvert)"
  d handleEvent: $1 value.
  list selectItem: (list items detect: [:r | r isString not and: [r title = 'Courses']]).
  d handleEvent: 32.
  ((Outline load: '/notes/maison.st') tasks first state) printNl.
  "Entrée : ouvre le plan et sélectionne la tâche"
  list selectItem: (list items detect: [:r | r isString not and: [r title = 'Relire']]).
  d handleEvent: Key enter.
  tool := OutlineTool openTools last.
  tool path printNl.
  tool tree selectedItem title printNl.
  (d active == tool window) printNl.
  "plan ouvert : Espace passe par son historique (annulable, plan modifié)"
  d activate: atool window.
  d handleEvent: 32.
  tool tree selectedItem state printNl.
  tool isModified printNl.
  tool undo.
  tool tree selectedItem state printNl.
  "Entrée sur un plan déjà ouvert : l'outil existant est réutilisé"
  d activate: atool window.
  d handleEvent: Key enter.
  OutlineTool openTools size printNl.
  "l'agenda prend le plan vivant de l'outil (modification non enregistrée visible)"
  tool tree selectNode: (tool outline tasks detect: [:x | x title = 'Publier']).
  tool run: (tool tree selectedItem editSet: #rename: get: #title to: 'Publier v2').
  d activate: atool window.
  d handleEvent: $r value.
  (atool agenda entries anySatisfy: [:e | e title = 'Publier v2']) printNl.
  ((Outline load: '/notes/projet.st') tasks anySatisfy: [:x | x title = 'Publier v2']) printNl.
  "r recharge (fichier modifié ailleurs)"
  (Outline title: 'Maison' do: [:n1 | n1 task: 'Jardin' do: [:n2 | n2 due: today]]) saveTo: '/notes/maison.st'.
  d activate: atool window.
  d handleEvent: $r value.
  (atool list items anySatisfy: [:r | r isString not and: [r title = 'Jardin']]) printNl.
  "fermer l'outil du plan le retire des outils ouverts"
  d close: tool window.
  "plan modifié : confirmation, n = abandonner les modifications"
  (OutlineTool openTools includes: tool) printNl.
  d handleEvent: $n value.
  (OutlineTool openTools includes: tool) printNl.
  "agenda d'un plan ouvert (menu de l'outil)"
  tool := OutlineTool openIn: d outline: o.
  atool := tool agenda.
  atool window title printNl.
  atool agenda size printNl
]
