"Migration (étape 7) : au premier lancement de l'outil Plans (aucune base, des plans dans le
 répertoire courant), import proposé dans une base « plans » ; commande des shells plans
 (liste, création, import, vérification et reconstruction de l'index, base par défaut,
 renommage, oubli) ; Ctrl-N dans un plan d'une base = nouveau plan de cette base"
Eval [
  | d tool t b r |
  PlanBases path: '/reg/bases'.
  AgendaTool filterPath: '/reg/agenda'.
  Fs mkdir: '/home'.
  Fs mkdir: '/home/notes'.
  (Outline title: 'Courses' do: [:p | p task: 'pain' do: [:x | x due: Date today]]) saveTo: '/home/notes/courses.st'.
  (Outline title: 'Voyage' do: [:p | p task: 'billets'. p task: 'valise']) saveTo: '/home/notes/voyage.st'.
  Fs write: '/home/notes/autre.st' with: 'Transcript showCr: 1'.
  Fs chdir: '/home/notes'.
  "--- premier lancement : import proposé (o)"
  d := Desktop on: (Screen width: 120 height: 30).
  tool := OutlineTool new attachTo: d; start; yourself.
  d handleEvent: $o value.
  PlanBases names printNl.
  b := PlanBases named: 'plans'.
  b directory printNl.
  (b outlines collect: [:o | o title]) printNl.
  (b outlines allSatisfy: [:o | o isTrusted not]) printNl.
  t := OutlineTool openTools detect: [:x | x base == b] ifNone: [nil].
  t outline title printNl.
  "Ctrl-N : nouveau plan dans la même base"
  t newWindow.
  d handleEvent: $X value.
  d handleEvent: Key enter.
  (b outlines collect: [:o | o title]) printNl.
  "lancement suivant : une base existe, rien n'est proposé"
  (OutlineTool new attachTo: d; start; yourself) base printNl.
  "--- commande plans"
  plans value printNl.
  (plans create: 'travail' in: '/plans/travail') name printNl.
  r := plans import: '/home/notes' into: 'travail'.
  r printNl.
  (plans importFile: '/home/notes/voyage.st' into: 'travail') printNl.
  plans value printNl.
  (plans verify: 'travail') printNl.
  (plans reindex: 'travail') printNl.
  plans default: 'travail'.
  PlanBases current defaultName printNl.
  (plans rename: 'travail' to: 'boulot') printNl.
  PlanBases names printNl.
  (plans forget: 'boulot') printNl.
  PlanBases names printNl.
  (plans register: '/plans/travail') name printNl.
  ([plans import: '/home/notes' into: 'absente'] on: PlanBaseError do: [:e | e messageText]) printNl.
  (plans helpText splitLines first: 2) printNl.
  "--- l'agenda des bases réunit les deux"
  ((Agenda bases: nil) entries collect: [:e | e baseName , ':' , e title]) asArray printNl.
  PlanBases current closeAll.
  'fin' printNl
]
