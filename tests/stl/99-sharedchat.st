"Croquet, étape 8 : discussion partagée — deux participants s'écrivent, un troisième arrive avec
 l'historique ; les entrées sans sens sont ignorées ; les textes trop longs sont coupés"
Eval [
  | waitFor r d1 d2 d3 c1 c2 c3 type long |
  Processor timeSlice: 0.
  waitFor := [:blk | | n | n := 0. [blk value or: [n >= 3000]] whileFalse: [(Delay forMilliseconds: 10) wait. n := n + 1]. blk value].
  type := [:d :s | s codePoints do: [:c | d handleKey: c]. d handleKey: Key enter].
  VmWorld makeTemplate.
  r := Reflector new.
  r tickMs: 50.
  r listenOn: 47641.
  d1 := Desktop on: (Screen width: 80 height: 24).
  d2 := Desktop on: (Screen width: 80 height: 24).
  c1 := SharedChat join: 'thé' at: 'localhost:47641' in: d1 as: 'alice'.
  (waitFor value: [c1 isReady]) printNl.
  type value: d1 value: 'bonjour'.
  (waitFor value: [c1 lines size = 1]) printNl.
  c2 := SharedChat join: 'thé' at: 'localhost:47641' in: d2 as: 'bob'.
  (waitFor value: [c2 isReady]) printNl.
  c2 lines printNl.
  type value: d2 value: 'salut, ça va ?'.
  type value: d1 value: 'très bien'.
  (waitFor value: [c1 lines size = 3 and: [c2 lines size = 3]]) printNl.
  (c1 lines = c2 lines) printNl.
  c1 input text printNl.
  "ignorés : texte vide, pas une chaîne, sélecteur non déclaré ; coupé : trop long"
  c1 link do: #say:as: with: #('' 'alice').
  c1 link do: #say:as: with: #(42 'alice').
  c1 link do: #messages with: #().
  long := (String new: 4095 withAll: $x) , 'é'.
  c1 link do: #say:as: with: {long. 'alice'}.
  (waitFor value: [c2 lines size = 4]) printNl.
  c2 lines last size printNl.
  d3 := Desktop on: (Screen width: 80 height: 24).
  c3 := SharedChat join: 'thé' at: 'localhost:47641' in: d3 as: 'carole'.
  (waitFor value: [c3 isReady]) printNl.
  (c3 lines = c1 lines) printNl.
  (c3 lines first: 3) printNl.
  {c1 link session divergences. c2 link session divergences. c3 link session divergences} printNl.
  c1 forceQuit. c2 forceQuit. c3 forceQuit.
  r close.
  'fin' displayNl
]
