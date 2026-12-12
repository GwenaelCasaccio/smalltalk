"Croquet, étape 8 : plan partagé — deux outils des plans éditent le même plan (ajout, attribut,
 déplacement, suppression, groupe) ; deux modifications sur la même version : la seconde est
 refusée ; des opérations forgées (cycle, autre classe, données invalides, chemin absent) sont
 refusées sans rien changer ; un troisième arrive avec le plan ; les copies des hôtes ne sont pas
 de confiance (le code d'un pair n'y est jamais évalué)"
Eval [
  | waitFor r d1 d2 d3 p1 p2 p3 o dsl same v |
  Processor timeSlice: 0.
  waitFor := [:blk | | n | n := 0. [blk value or: [n >= 3000]] whileFalse: [(Delay forMilliseconds: 10) wait. n := n + 1]. blk value].
  dsl := [:p | p outline dslString].
  same := [:a :b | waitFor value: [a knownVersion = b knownVersion and: [(dsl value: a) = (dsl value: b)]]].
  VmWorld makeTemplate.
  r := Reflector new.
  r tickMs: 50.
  r listenOn: 47642.
  o := Outline title: 'Projet' do: [:n | n task: 'Étape 1'. n note: 'texte'].
  d1 := Desktop on: (Screen width: 100 height: 30).
  d2 := Desktop on: (Screen width: 100 height: 30).
  p1 := SharedOutlineTool join: 'plan' at: 'localhost:47642' in: d1 outline: o.
  (waitFor value: [p1 isReady]) printNl.
  p1 window title printNl.
  p2 := SharedOutlineTool join: 'plan' at: 'localhost:47642' in: d2.
  (waitFor value: [p2 isReady]) printNl.
  (same value: p1 value: p2) printNl.
  (dsl value: p2) displayNl.
  "ajout, attribut, déplacement"
  p1 run: (p1 outline editAppend: (Task new title: 'Étape 2')).
  (waitFor value: [p2 knownVersion = 1]) printNl.
  p2 run: (p2 outline children first editSet: #rename: get: #title to: 'Première').
  (waitFor value: [p1 knownVersion = 2]) printNl.
  p1 run: p1 outline children last editMoveUp.
  (waitFor value: [p2 knownVersion = 3]) printNl.
  (same value: p1 value: p2) printNl.
  (dsl value: p1) displayNl.
  "un groupe : une section et une tâche dedans, puis la note supprimée"
  p2 run: (OutlineGroup new edits: {p2 outline editAppend: (Section new title: 'Suite')}).
  (waitFor value: [p1 knownVersion = 4]) printNl.
  p1 run: (p1 outline children last editAppend: (Task new title: 'Dedans')).
  (waitFor value: [p2 knownVersion = 5]) printNl.
  p2 run: (p2 outline children detect: [:x | x isNote]) editRemove.
  (waitFor value: [p1 knownVersion = 6]) printNl.
  (same value: p1 value: p2) printNl.
  (dsl value: p2) displayNl.
  "en même temps sur la même version : une seule passe"
  v := p1 knownVersion.
  p1 run: (p1 outline children first editSet: #rename: get: #title to: 'Un').
  p2 run: (p2 outline children first editSet: #rename: get: #title to: 'Deux').
  (waitFor value: [p1 knownVersion = (v + 1)]) printNl.
  (same value: p1 value: p2) printNl.
  ((#('Un' 'Deux') includes: p1 outline children first title)) printNl.
  "le gagnant dépend du rythme : un titre fixe pour la suite (le plan est affiché à la fin)"
  v := p1 knownVersion.
  p1 run: (p1 outline children first editSet: #rename: get: #title to: 'Choisi').
  (waitFor value: [p1 knownVersion = (v + 1) and: [p2 knownVersion = (v + 1)]]) printNl.
  "forgées : section déplacée dans sa propre tâche, attributs d'une autre classe, données invalides,
   chemin absent"
  v := p1 knownVersion.
  p1 link do: #apply:base: with: {{{#move. #(3). #(3 1). 1}}. v}.
  p1 link do: #apply:base: with: {{{#replace. #(1). SharedOutlineOps encodeNode: (Note new text: 'x')}}. v}.
  p1 link do: #apply:base: with: {{{#insert. #(). 1. 'pas des données'}}. v}.
  p1 link do: #apply:base: with: {{{#remove. #(9 9)}}. v}.
  p1 link do: #apply:base: with: {{{#remove. #()}}. v}.
  p1 link do: #apply:base: with: {{#(#insert). 42}. v}.
  p1 run: (p1 outline children last editAppend: (Task new title: 'Après')).
  (waitFor value: [p2 knownVersion = (v + 1)]) printNl.
  (same value: p1 value: p2) printNl.
  "un troisième"
  d3 := Desktop on: (Screen width: 100 height: 30).
  p3 := SharedOutlineTool join: 'plan' at: 'localhost:47642' in: d3.
  (waitFor value: [p3 isReady]) printNl.
  (same value: p1 value: p3) printNl.
  {p1 outline isTrusted. p2 outline isTrusted. p3 outline isTrusted} printNl.
  (dsl value: p3) displayNl.
  {p1 link session divergences. p2 link session divergences. p3 link session divergences} printNl.
  p1 forceQuit. p2 forceQuit. p3 forceQuit.
  r close.
  'fin' displayNl
]
