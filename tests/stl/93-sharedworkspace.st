"Croquet, étape 7 : Workspace collaboratif — le modèle (texte, évaluations) dans la réplique de la
 session, une vue par hôte. Deux bureaux tapent chacun à un endroit, en même temps : les deux textes
 finissent identiques et gardent les deux frappes ; Print it insère le résultat pour tous ; les
 variables d'un do-it sont celles de tous ; un troisième arrive plus tard avec le texte et les
 résultats"
"le modèle seul (sans réplique) : ses publications gardées"
SharedWorkspaceModel subclass: TestWsModel [
  | events |
  events [ ^events ifNil: [events := OrderedCollection new] ]
  publish: e [ self events add: e ]
  as: p do: sel with: args [ self replicaInput: {#do. sel. args. p} ]
]

Eval [
  | m |
  m := TestWsModel new.
  m as: 1 do: #edit:from:to:text: with: #(0 0 0 'abcdef').
  "deux insertions au même point sur la version 1 : celle arrivée en second va après"
  m as: 1 do: #edit:from:to:text: with: #(1 3 3 'X').
  m as: 2 do: #edit:from:to:text: with: #(1 3 3 'Y').
  m text printNl.
  "suppressions qui se chevauchent (version 3 : abcXYdef) : de b à X par 1, de X à d par 2"
  m as: 1 do: #edit:from:to:text: with: #(3 1 4 '').
  m as: 2 do: #edit:from:to:text: with: #(3 3 6 '').
  m text printNl.
  "le même participant enchaîne sur une version ancienne : ses propres modifications sont déjà dans
   ses positions"
  m as: 3 do: #edit:from:to:text: with: {m version. 0. 0. 'p'}.
  m as: 3 do: #edit:from:to:text: with: {m version - 1. 1. 1. 'q'}.
  m text printNl.
  "refusés : version future, positions qui ne sont pas des entiers, sélecteur non déclaré"
  m as: 1 do: #edit:from:to:text: with: {m version + 1. 0. 0. 'z'}.
  m as: 1 do: #edit:from:to:text: with: {m version. 'a'. 0. 'z'}.
  m as: 1 do: #apply:to:text:by: with: #(0 0 'z' 1).
  m as: 1 do: #edit:from:to:text: with: {m version. -5. 99. 'tout'}.
  {m text. m version. (m events select: [:e | e first = #edit]) size} printNl.
  (SharedWorkspaceModel map: 5 through: #(1 2 4 'xyz' 1) start: true) printNl
]

Eval [
  | waitFor r d1 d2 d3 w1 w2 w3 same type |
  Processor timeSlice: 0.
  waitFor := [:blk | | n | n := 0. [blk value or: [n >= 3000]] whileFalse: [(Delay forMilliseconds: 10) wait. n := n + 1]. blk value].
  same := [:a :b | waitFor value: [a pending isEmpty and: [b pending isEmpty and: [a editor text = b editor text]]]].
  type := [:d :s | s do: [:c | d handleKey: (c = Character cr ifTrue: [Key enter] ifFalse: [c value])]].
  VmWorld makeTemplate.
  r := Reflector new.
  r tickMs: 50.
  r listenOn: 47640.
  d1 := Desktop on: (Screen width: 100 height: 30).
  d2 := Desktop on: (Screen width: 100 height: 30).
  w1 := SharedWorkspace join: 'ws' at: 'localhost:47640' in: d1.
  (waitFor value: [w1 isReady]) printNl.
  w1 window title printNl.
  type value: d1 value: '3 + 4'.
  w2 := SharedWorkspace join: 'ws' at: 'localhost:47640' in: d2.
  (waitFor value: [w2 isReady]) printNl.
  (same value: w1 value: w2) printNl.
  w2 editor text printNl.
  "en même temps : l'un au début, l'autre à la fin"
  w2 editor row: 0 col: 0.
  type value: d2 value: '1 + '.
  w1 editor row: 0 col: 5.
  type value: d1 value: ' + 2'.
  (same value: w1 value: w2) printNl.
  w1 editor text printNl.
  "Print it chez le deuxième : le résultat inséré pour tous"
  d2 handleKey: $p value + 67108864.
  (waitFor value: [w1 editor text includesSubstring: '10']) printNl.
  (same value: w1 value: w2) printNl.
  w2 editor text printNl.
  "variables partagées"
  w1 editor moveToEnd.
  type value: d1 value: (String with: Character cr) , 'x := 42'.
  d1 handleKey: $d value + 67108864.
  (waitFor value: [w2 output text includesSubstring: '42']) printNl.
  w2 editor moveToEnd.
  type value: d2 value: (String with: Character cr) , 'x + 1'.
  d2 handleKey: $p value + 67108864.
  (waitFor value: [w1 editor text includesSubstring: '43']) printNl.
  (same value: w1 value: w2) printNl.
  "un troisième, plus tard"
  d3 := Desktop on: (Screen width: 100 height: 30).
  w3 := SharedWorkspace join: 'ws' at: 'localhost:47640' in: d3.
  (waitFor value: [w3 isReady]) printNl.
  (same value: w1 value: w3) printNl.
  (w3 output text includesSubstring: '43') printNl.
  w3 editor text displayNl.
  {w1 link session divergences. w2 link session divergences. w3 link session divergences. w3 link session lastError} printNl.
  w1 forceQuit. w2 forceQuit. w3 forceQuit.
  r close.
  'fin' displayNl
]
