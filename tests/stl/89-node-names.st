"Distribution, étape 6 : noms — registre d'un nœud, nom déjà pris, publication aux pairs
 (NodeService>>whereis:, names), nom retiré à la mort de la VM nommée, recherche sur tous les
 pairs (globalWhereis:)"
Object subclass: NnCounter [
  | n |
  add: k [ n := (n ifNil: [0]) + k. ^n ]
]
Eval [
  | alpha beta gamma p q c vm ok waitFor |
  Processor timeSlice: 0.
  waitFor := [:blk | | k | k := 0. [blk value or: [k >= 300]] whileFalse: [(Delay forMilliseconds: 10) wait. k := k + 1]. blk value].
  VmWorld makeTemplate.
  beta := Node named: 'beta'.
  beta service: [:peer | NodeService forPeer: peer].
  beta listenOn: 47550.
  gamma := Node named: 'gamma'.
  gamma service: [:peer | NodeService forPeer: peer].
  gamma listenOn: 47551.
  alpha := Node named: 'alpha'.
  c := NnCounter new.
  beta register: c as: 'compteur'.
  ((beta whereis: 'compteur') == c) printNl.
  ((beta whereis: #compteur) == c) printNl.
  (beta whereis: 'absent') printNl.
  ok := [beta register: NnCounter new as: 'compteur'. #pris] on: NodeError do: [:e | e messageText].
  ok printNl.

  "--- publié aux pairs"
  p := alpha connect: 'localhost:47550'.
  q := alpha connect: 'localhost:47551'.
  p root names wait printNl.
  ((p root whereis: 'compteur') add: 5) wait printNl.
  c add: 0.
  ((p root whereis: 'compteur') add: 1) wait printNl.
  (p root whereis: 'absent') wait printNl.

  "--- une VM nommée perd son nom à sa mort"
  vm := VmWorld fromTemplate.
  gamma register: vm as: 'calcul'.
  gamma registry names printNl.
  vm kill.
  (waitFor value: [(gamma whereis: 'calcul') isNil]) printNl.

  "--- recherche sur tous les pairs"
  gamma register: NnCounter new as: 'autre'.
  ((alpha globalWhereis: 'autre') wait add: 2) wait printNl.
  ((alpha globalWhereis: 'compteur') wait add: 1) wait printNl.
  (alpha globalWhereis: 'personne') wait printNl.
  alpha register: c as: 'local'.
  ((alpha globalWhereis: 'local') wait == c) printNl.

  "--- désinscription"
  ((beta unregister: 'compteur') == c) printNl.
  (p root whereis: 'compteur') wait printNl.
  "un pair perdu : sa VM nommée (une FarRef) perd son nom"
  vm := p root spawn wait.
  alpha register: vm as: 'distante'.
  p close.
  (waitFor value: [(alpha whereis: 'distante') isNil]) printNl.
  beta close. gamma close.
  Transcript showCr: 'fin'
]
