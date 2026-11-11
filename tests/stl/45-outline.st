"Plans : modèle (arbre de nœuds, tâches et workflow, cases, tableaux, code, liens, visiteur)"
OutlineVisitor subclass: TitleCollector [
  | out |
  out [ ^out ifNil: [out := OrderedCollection new] ]
  visitNode: n [ self out add: (String new: n depth withAll: $ ) , n kind , ':' , n title. super visitNode: n ]
]
OutlineVisitor subclass: TaskCounter [
  | n |
  n [ ^n ifNil: [0] ]
  visitTask: t [ n := self n + 1. ^super visitTask: t ]
]
Eval [
  | o plan s t1 t2 t3 note cl tbl code ln wf r v err ids |
  o := Outline title: 'Projet VM'.
  o title printNl.
  plan := o add: (Section title: 'Plan').
  t1 := plan add: (Task title: 'Étape 1').
  t2 := plan add: (Task title: 'Étape 2').
  t3 := t2 add: (Task title: 'Sous-tâche').
  note := plan add: (Note text: 'Première ligne
deuxième ligne').
  cl := plan add: (Checklist items: #('lexer' #('parser' true))).
  "--- structure"
  plan children size printNl.
  t3 depth printNl.
  (t3 outline == o) printNl.
  t2 index printNl.
  t1 nextSibling printNl.
  t1 previousSibling printNl.
  note title printNl.
  (t3 isDescendantOf: plan) printNl.
  (plan isDescendantOf: t3) printNl.
  "--- tâches et workflow"
  t1 state printNl.
  t1 advance. t1 state printNl.
  t1 advance. t1 state printNl. t1 isComplete printNl.
  t1 advance. t1 state printNl.
  t1 retreat. t1 state printNl.
  t2 state: #done.
  t2 isComplete printNl.
  r := [t2 state: #bidon. #accepte] on: Error do: [:e | e messageText].
  r printNl.
  t2 priority: 1. t2 priority printNl.
  r := [t2 priority: 0. #accepte] on: Error do: [:e | e messageText].
  r printNl.
  t2 tags: #(#vm #lisp). t2 addTag: #st. t2 addTag: #vm.
  t2 tags printNl.
  t2 removeTag: #lisp. t2 tags printNl.
  (o tasksTagged: #st) size printNl.
  o openTasks printNl.
  o doneTasks printNl.
  "workflow propre au plan"
  wf := TaskWorkflow states: #(#idee #encours #fait #abandon) done: #(#fait #abandon).
  o workflow: wf.
  t3 state printNl.
  t3 state: #abandon. t3 isComplete printNl.
  t3 advance. t3 state printNl.
  r := [TaskWorkflow states: #(#a) done: #(#b)] on: Error do: [:e | e messageText].
  r printNl.
  o workflow: TaskWorkflow default.
  t3 state: #todo.
  "--- cases et progression"
  cl items size printNl.
  (cl items collect: [:i | i isChecked]) printNl.
  cl isComplete printNl.
  cl items first toggle.
  cl isComplete printNl.
  plan progress printNl.
  plan progressString printNl.
  cl progressString printNl.
  "--- tableau"
  tbl := plan add: (OutlineTable rows: #(#('banc' 'avant' 'après') #('loop' 1280) #('fib' 3022 2832))).
  tbl width printNl. tbl height printNl.
  (tbl at: 2 at: 3) printNl.
  tbl at: 2 at: 3 put: 1280.
  (tbl column: 3) printNl.
  tbl addColumn. tbl width printNl.
  tbl removeColumn: 4. tbl width printNl.
  tbl insertRow: #('blocks' 3592 3395) at: 2.
  (tbl column: 1) printNl.
  tbl removeRow: 2. tbl height printNl.
  "--- code et liens"
  code := plan add: (CodeBlock source: '3 + 4' language: #smalltalk).
  code language printNl. code title printNl. code result printNl.
  code result: '7'. code result printNl.
  ln := plan add: (Link to: t2 label: 'voir étape 2').
  ln isInternal printNl.
  (ln resolve == t2) printNl.
  ln label printNl.
  (plan add: (Link label: 'notes' target: 'notes.st')) isFile printNl.
  (Link label: 'perdu' target: 999) resolve printNl.
  "identifiants : uniques, nodeWithId: ne les attribue pas"
  ids := (o allNodes collect: [:n | n id]) asArray.
  (ids asSortedArray = (1 to: ids size) asArray) printNl.
  (o nodeWithId: t3 id) == t3 ifTrue: ['trouvé' printNl].
  "--- déplacements : insertion, avant / après, d'un parent à l'autre"
  s := o add: (Section title: 'Archive').
  s add: t1.
  (t1 parent == s) printNl.
  plan children size printNl.
  plan add: t1 before: t2.
  (plan indexOfChild: t1) printNl.
  s children size printNl.
  plan add: s after: t2.
  (s parent == plan) printNl.
  s index printNl.
  r := [s add: plan] on: Error do: [:e | e messageText].
  r printNl.
  r := [plan insert: (Note text: 'x') at: 99] on: Error do: [:e | e messageText].
  r printNl.
  s remove.
  s parent printNl.
  plan children size printNl.
  "un sous-arbre détaché garde ses identifiants ; réadopté, le plan n'en redonne pas de doublon"
  v := t3 id.
  t3 remove.
  t3 outline printNl.
  o add: t3.
  ((o allNodes collect: [:n | n id]) asArray asSortedArray size = (o allNodes size)) printNl.
  (t3 id = v) printNl.
  (o add: (Note text: 'nouvelle')) id > v ifTrue: ['id neuf' printNl].
  "--- visiteurs"
  v := TitleCollector new.
  v visit: o.
  v out do: [:line | line displayNl].
  (TaskCounter new visit: o; n) printNl.
  o printNl.
  t2 printNl
]
