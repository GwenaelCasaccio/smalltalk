"Plans dans une base (étape 2) : aller-retour (le plan relu donne le même DSL), identifiants
 attribués à l'ajout, retrait, copie et déplacement entre bases (confiance gardée), import d'un
 fichier (non fiable) et d'un répertoire, export, liens entre plans de bases différentes"
Eval [
  | reg a b o o2 dsl k t c r lk f |
  PlanBases path: '/reg/bases'.
  reg := PlanBases current.
  a := reg create: 'travail' in: '/plans/travail'.
  b := reg create: 'perso' in: '/plans/perso'.
  "--- un plan de tous les genres de nœuds"
  o := Outline title: 'Projet' do: [:p |
    p section: 'Préparer' do: [:s |
      s task: 'écrire le plan' do: [:x | x priority: 1; due: (Date year: 2026 month: 11 day: 20); tags: #(#bureau #vm)].
      s task: 'relire' do: [:x | x state: #doing].
      s note: 'deux lignes
de texte'.
      s checklist: 'courses' do: [:l | l item: 'pain' checked: true. l item: 'lait' checked: false]].
    p table: #(#('a' 'b') #(1 2)).
    p code: '3 + 4' language: #smalltalk.
    p link: 'vers le site' to: 'https://example.org'].
  o workflow: (TaskWorkflow states: #(#todo #doing #done #cancelled) done: #(#done #cancelled)).
  (o allNodes select: [:n | n rawId notNil]) size printNl.
  k := a add: o.
  k printNl.
  (o allNodes allSatisfy: [:n | n == o or: [n rawId notNil]]) printNl.
  (a add: o) printNl.
  a size printNl.
  dsl := o dslString.
  "--- fermée puis rouverte : relue depuis le journal"
  a close.
  PlanBases path: '/reg/bases'.
  reg := PlanBases current.
  a := reg named: 'travail'.
  o2 := a outlineAt: k.
  (o2 == o) printNl.
  (o2 dslString = dsl) printNl.
  o2 title printNl.
  o2 isTrusted printNl.
  (o2 tasks collect: [:x | x state]) asArray printNl.
  o2 workflow states printNl.
  ((a outlineNamed: 'Projet') == o2) printNl.
  (a outlineNamed: 'Absent') printNl.
  (a numberOf: o2) printNl.
  "--- une modification hors transaction est refusée ; dans une transaction, elle est gardée"
  t := o2 tasks first.
  ([t title: 'autre'] on: DbError do: [:e | e messageText]) printNl.
  t title printNl.
  a db transaction: [t title: 'écrire le plan (v2)'].
  a close.
  a := (PlanBases path: '/reg/bases'; current) named: 'travail'.
  (a outlineAt: k) tasks first title printNl.
  reg := PlanBases current.
  "--- copie dans une autre base : objets distincts, même DSL, confiance gardée"
  o2 := a outlineAt: k.
  c := a copy: o2 to: (reg named: 'perso').
  b := reg named: 'perso'.
  b size printNl.
  (c == o2) printNl.
  (c dslString = o2 dslString) printNl.
  c isTrusted printNl.
  "--- déplacement : copie puis retrait"
  r := b move: c to: a.
  b size printNl.
  a size printNl.
  ((a numberOf: r) = (k + 1)) printNl.
  "--- import : non fiable, rien ne s'évalue dans la session"
  Fs mkdir: '/fichiers'.
  (Outline title: 'Importé' do: [:p | p task: 'x'. p code: 'Smalltalk at: #Pirate put: 1' language: #smalltalk])
    saveTo: '/fichiers/a.st'.
  Fs write: '/fichiers/b.st' with: 'Outline title: ''Cassé'' do: [:p | p task: ]'.
  Fs write: '/fichiers/c.st' with: 'Smalltalk at: #Pirate put: 2'.
  Fs write: '/fichiers/d.txt' with: 'rien'.
  o := b import: '/fichiers/a.st'.
  o title printNl.
  o isTrusted printNl.
  (Smalltalk includesKey: #Pirate) printNl.
  r := b importDirectory: '/fichiers'.
  ((r at: 1) collect: [:x | x title]) printNl.
  ((r at: 2) collect: [:x | x key]) printNl.
  b size printNl.
  "--- export : relisible"
  b export: o to: '/fichiers/export.st'.
  ((Outline load: '/fichiers/export.st') dslString = o dslString) printNl.
  "--- liens entre plans de bases différentes"
  f := (a outlineAt: k) tasks first.
  (a addressOf: f) printNl.
  lk := Link toNode: f inBase: a label: 'la tâche'.
  lk isPlanLink printNl.
  lk isFile printNl.
  lk isInternal printNl.
  lk planAddress printNl.
  (lk resolvePlan == f) printNl.
  b db transaction: [o add: lk].
  (o children last resolvePlan == f) printNl.
  (Link label: 'x' target: 'plan://inconnue/1#1') resolvePlan printNl.
  (Link label: 'x' target: 'plan://travail/99#1') resolvePlan printNl.
  (Link label: 'x' target: 'plan://travail') planAddress printNl.
  (Link label: 'x' target: '/un/fichier') isFile printNl.
  ([a addressOf: (Task title: 'seule')] on: PlanBaseError do: [:e | e messageText]) printNl.
  "--- retrait"
  a remove: (a outlineAt: k).
  (a outlineAt: k) printNl.
  ([a remove: (Outline title: 'z')] on: PlanBaseError do: [:e | e messageText]) printNl.
  ([a add: 3] on: PlanBaseError do: [:e | e messageText]) printNl.
  reg closeAll.
  'fin' printNl
]
