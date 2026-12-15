"unités: 1000 — tableur : une unité = recalculer une case d'une chaîne de 200 formules recopiées (A2 = A1 + 2 …, code partagé, dépendances gardées), cinq fois après un changement de A1 ; plus une somme de colonne"
Eval [
  | s |
  s := Sheet named: 'banc'.
  s at: 'A1' put: 0.
  s batch: [2 to: 200 do: [:i | s at: {i. 1} formula: 'A' , (i - 1) printString , ' + 2']].
  s at: 'B1' formula: 'A sum'.
  s at: 'B1'.
  1 to: 5 do: [:k | s at: 'A1' put: k. s at: 'B1'].
  (s at: 'B1') = (5 * 200 + (199 * 200)) ifFalse: [self error: 'banc du tableur faux']
]
