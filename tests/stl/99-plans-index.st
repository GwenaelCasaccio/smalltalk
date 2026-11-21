"Index des tâches d'une base (étape 4) : tenu à chaque modification (outil, ajout, retrait,
 déplacement entre bases), comparé aux plans après 500 modifications pseudo-aléatoires (verifyIndex),
 reconstruit (reindex), lu sans charger les plans (taskOf:)"
Eval [
  | reg a b o k d tool seed rnd nodes ops show e n |
  PlanBases path: '/reg/bases'.
  reg := PlanBases current.
  a := reg create: 'travail' in: '/plans/travail'.
  b := reg create: 'perso' in: '/plans/perso'.
  show := [:base | ((base taskEntries collect: [:x | x title , ' ' , x state , (x isComplete ifTrue: [' fini'] ifFalse: ['']) ,
    (x due isNil ifTrue: [''] ifFalse: [' ' , x due isoString]) , ' ' , x tags printString , ' ' , x planTitle]) asArray) printNl].
  o := Outline title: 'Projet' do: [:p |
    p section: 'Préparer' do: [:x | x task: 'écrire' do: [:t | t due: (Date year: 2026 month: 11 day: 20); tags: #(#bureau)]. x task: 'relire'].
    p task: 'livrer'].
  k := a add: o.
  show value: a.
  a verifyIndex printNl.
  "--- l'outil tient l'index"
  d := Desktop on: (Screen width: 100 height: 30).
  tool := OutlineTool openIn: d base: a number: k.
  o := tool outline.
  tool tree selectNode: o tasks first.
  tool cycle. tool cycle.
  tool run: (o tasks last editSet: #tags: get: #tags to: #(#urgent)).
  tool run: (o tasks last editSet: #rename: get: #title to: 'livrer vite').
  show value: a.
  "une section supprimée emporte ses tâches de l'index ; annuler les rend"
  tool tree selectNode: o children first.
  tool removeNode.
  show value: a.
  tool undo.
  show value: a.
  tool run: (o editAppend: (Task title: 'nouvelle')).
  tool run: (o editSet: #title: get: #title to: 'Projet 2').
  show value: a.
  a verifyIndex printNl.
  "--- 500 modifications pseudo-aléatoires"
  seed := 12345.
  rnd := [:m | seed := (seed * 1103515245 + 12345) \\ 2147483648. seed // 65536 \\ m + 1].
  ops := 0.
  1 to: 500 do: [:i | | node r edit |
    nodes := o allNodes asArray copyFrom: 2 to: o allNodes size.
    node := nodes isEmpty ifTrue: [nil] ifFalse: [nodes at: (rnd value: nodes size)].
    r := rnd value: 10.
    edit := nil.
    (node isNil or: [r = 1]) ifTrue: [edit := (node isNil ifTrue: [o] ifFalse: [node]) editAppend: (Task title: 't' , i printString)].
    (edit isNil and: [r = 2]) ifTrue: [edit := node editInsertAfter: (Section title: 's' , i printString)].
    (edit isNil and: [r = 3 and: [nodes size > 8]]) ifTrue: [edit := node editRemove].
    (edit isNil and: [r = 4 and: [node isTask]]) ifTrue: [edit := node editAdvance].
    (edit isNil and: [r = 5 and: [node isTask]]) ifTrue: [edit := node editSet: #due: get: #due to: (Date year: 2026 month: 11 day: (rnd value: 28))].
    (edit isNil and: [r = 6 and: [node isTask]]) ifTrue: [edit := node editSet: #tags: get: #tags to: ((rnd value: 2) = 1 ifTrue: [#(#a)] ifFalse: [#()])].
    (edit isNil and: [r = 7]) ifTrue: [edit := node editDemote].
    (edit isNil and: [r = 8]) ifTrue: [edit := node editPromote].
    (edit isNil and: [r = 9 and: [node isTask]]) ifTrue: [edit := node editSet: #rename: get: #title to: 'r' , i printString].
    (edit isNil and: [r = 10 and: [tool history canUndo]]) ifTrue: [tool undo. ops := ops + 1].
    edit isNil ifFalse: [tool run: edit. ops := ops + 1]].
  (ops > 300) printNl.
  a verifyIndex printNl.
  (a taskEntries size = o tasks size) printNl.
  "--- relu sans charger les plans : base rouverte, entrées puis la tâche d'une entrée"
  d close: tool window.
  reg closeAll.
  PlanBases path: '/reg/bases'.
  reg := PlanBases current.
  a := reg named: 'travail'.
  a verifyIndex printNl.
  e := a taskEntries first.
  ((a taskOf: e) title = e title) printNl.
  (a taskOf: e) isTask printNl.
  "--- reconstruction, retrait d'un plan, déplacement vers une autre base"
  n := a taskEntries size.
  (a reindex = n) printNl.
  a verifyIndex printNl.
  o := Outline title: 'Second' do: [:p | p task: 'x'. p task: 'y'].
  a add: o.
  (a taskEntries size = (n + 2)) printNl.
  b := reg named: 'perso'.
  a move: o to: b.
  (a taskEntries size = n) printNl.
  show value: b.
  a remove: (a outlineAt: k).
  a taskEntries size printNl.
  a verifyIndex printNl.
  b verifyIndex printNl.
  reg closeAll.
  'fin' printNl
]
