"Lien en direct (étape 6) : avis de commit de la base objet (onCommit:), abonnements aux bases de
 plans (l'origine d'une modification ne reçoit pas son avis), agenda relu quand une tâche est
 ajoutée ou changée dans l'outil, outil relu quand l'agenda change une tâche ou qu'un code
 quelconque modifie le plan ; avis d'un autre processus pour un abonné sans processus : noté"
Eval [
  | reg a k d tool ag seen sub labels sem db notes |
  PlanBases path: '/reg/bases'.
  AgendaTool filterPath: '/reg/agenda'.
  reg := PlanBases current.
  a := reg create: 'travail' in: '/plans/travail'.
  k := a add: (Outline title: 'Projet' do: [:p | p task: 'existante' do: [:x | x due: Date today]]).
  labels := [:t | (t list labels select: [:l | (l startsWith: '──') not]) asArray].
  "--- avis de commit de la base objet"
  db := ObjectDB open: '/autre'.
  notes := OrderedCollection new.
  seen := db onCommit: [:n :session | notes add: n -> (session process == Processor activeProcess)].
  db transaction: [db at: #x put: 1].
  db transaction: [db at: #x put: 1].
  db transaction: [db at: #x put: 2].
  notes asArray printNl.
  db removeCommitListener: seen.
  db transaction: [db at: #x put: 3].
  notes size printNl.
  db close.
  "--- abonnements : l'origine n'est pas avisée"
  notes := OrderedCollection new.
  sub := a subscribe: #moi do: [:n | notes add: #moi].
  a subscribe: #autre do: [:n | notes add: #autre].
  PlanBase origin: #moi do: [a update: (a outlineAt: k) do: [(a outlineAt: k) title: 'Projet']].
  notes asArray printNl.
  a update: (a outlineAt: k) do: [(a outlineAt: k) title: 'Projet'].
  a unsubscribe: sub.
  notes asArray printNl.
  "--- outil et agenda ouverts"
  d := Desktop on: (Screen width: 120 height: 30).
  ag := AgendaTool openIn: d bases: nil.
  tool := OutlineTool openIn: d base: a number: k.
  (labels value: ag) printNl.
  "une tâche datée ajoutée dans l'outil apparaît dans l'agenda, sans le relire"
  tool run: (tool outline editAppend: (Task title: 'nouvelle')).
  tool run: (tool outline tasks last editSet: #due: get: #due to: Date today + 1).
  (labels value: ag) printNl.
  "état changé dans l'outil : l'agenda suit"
  tool tree selectNode: tool outline tasks first.
  tool cycle.
  (labels value: ag) printNl.
  "Espace dans l'agenda (l'outil a le plan) : l'outil a la modification dans son historique"
  ag list selectItem: (ag agenda entries detect: [:e | e title = 'nouvelle']).
  ag advance.
  tool outline tasks last state printNl.
  tool history size printNl.
  (labels value: ag) printNl.
  "un code quelconque modifie le plan : l'outil et l'agenda le relisent"
  a update: (a outlineAt: k) do: [(a outlineAt: k) tasks first title: 'renommée ailleurs'].
  tool outline tasks first title printNl.
  (tool tree labels anySatisfy: [:l | (l indexOfSubstring: 'renommée ailleurs') > 0]) printNl.
  (labels value: ag) printNl.
  "--- une frappe en cours n'est pas interrompue par un avis"
  tool changeText: [].
  tool baseChanged.
  tool isTextPending printNl.
  tool flushText.
  tool isTextPending printNl.
  "--- avis venu d'un autre processus pour un outil sans processus : noté, pas exécuté"
  sem := Semaphore new.
  [a update: (a outlineAt: k) do: [(a outlineAt: k) tasks last title: 'autre processus']. sem signal] fork.
  sem wait.
  tool outline tasks last title printNl.
  (a subscribers anySatisfy: [:s | s owner == tool and: [s takePending]]) printNl.
  tool reloadFromBase.
  tool outline tasks last title printNl.
  "--- fermés : plus abonnés"
  d close: tool window.
  d close: ag window.
  a subscribers size printNl.
  reg closeAll.
  'fin' printNl
]
