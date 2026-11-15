"Workspace : le texte évalué est vérifié avant l'évaluation (variables de la session typées par leur
 valeur, affectées sans déclaration suivies) ; problèmes marqués ⚠ et recopiés dans la sortie, sans
 empêcher l'évaluation ; menu Variables (types) ; Alt-T sur une variable de la session"
Eval [
  | d s ws ctrl |
  ctrl := [:c | Key withCtrl: c value].
  s := Screen width: 90 height: 26.
  d := Desktop on: s.
  ws := Workspace openIn: d.
  ws editor text: 'wsA := 3. wsB := ''x''. wsA + 1'.
  ws editor row: 0 col: 0.
  d handleEvent: (ctrl value: $d).
  ws output text displayNl.
  ws editor problems size printNl.
  "variable de la session : son type est celui de sa valeur"
  ws editor text: 'wsA , 2.
wsB size.
wsA foo: wsB'.
  ws editor row: 2 col: 0.
  d handleEvent: (ctrl value: $p).
  ws output text displayNl.
  d message displayNl.
  ws editor problemRows asArray printNl.
  "toute la sélection : lignes comptées depuis le début du texte"
  ws output text: ''.
  ws editor selectFrom: 0 col: 0 to: 2 col: 12.
  d handleEvent: (ctrl value: $d).
  ws output text displayNl.
  ws editor problemRows asSortedCollection asArray printNl.
  "bulle sur une variable de la session"
  ws editor clearSelection.
  ws editor row: 1 col: 1.
  ws editor toggleTypeTip.
  ws editor tipText displayNl.
  ws editor hideTip.
  "variables (types)"
  ws output text: ''.
  wsB := #(1 2).
  ws showVariables.
  ws output text displayNl.
  "vérification coupée : rien"
  TypeChecker enabled: false.
  ws output text: ''.
  ws editor text: 'wsA , 2'.
  d handleEvent: (ctrl value: $d).
  ws output text displayNl.
  TypeChecker enabled: true
]
