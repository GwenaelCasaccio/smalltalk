"Bords (plan des domaines, étape 1 ; un seul genre de bord depuis l'étape 6 du plan des bords et
 des vues) : sélecteurs explicites, tout permis ; fuites (self rendu, blocs, exceptions, ==, tables
 par identité), vérification des arguments, révocation, genre d'une référence (Edge kindOf:,
 edgeKind)"
Object subclass: EdgeBox [
  | items |
  EdgeBox class >> new [ ^self basicNew init ]
  init [ items := OrderedCollection new ]
  add: x [ items add: x. ^x ]
  items [ ^items ]
  me [ ^self ]
  call: aBlock [ ^aBlock value: self ]
  fail [ ^self error: 'secret interne' ]
  same: x [ ^x == self ]
]
Eval [
  | box f p e m r o d v try |
  try := [:blk | [blk value] on: Error do: [:x | x class name , ' : ' , x messageText]].
  '--- sélecteurs explicites' displayNl.
  box := EdgeBox new.
  f := Edge on: box allowing: #(#add: #items #me #call: #fail #same:).
  p := f proxy.
  {f edgeKind. Edge kindOf: p. Edge kindOf: box. p edgeKind} printNl.
  "arguments et résultats enveloppés : l'objet reçoit un mandataire de o, qui redevient o au retour ;
   la collection rendue est opaque"
  o := Object new.
  {(p add: o) == o. box items last == o. Edge kindOf: box items last. Edge kindOf: p items} printNl.
  "l'objet lui-même rendu : le mandataire, jamais l'objet"
  {p me == p. p me == box} printNl.
  "un bloc reçoit le mandataire de l'objet, pas l'objet"
  (p call: [:x | {x == box. x == p}]) printNl.
  "le mandataire repassé à l'objet redevient l'objet"
  (p same: p) printNl.
  "erreur : texte seulement"
  (try value: [p fail]) displayNl.
  "sélecteur non permis"
  (try value: [p init]) displayNl.
  "table par identité : le mandataire est une clé à part"
  d := IdentityDictionary new.
  d at: p put: 1. d at: box put: 2.
  d size printNl.
  "vérification des arguments"
  f check: [:sel :args | (args allSatisfy: [:x | x isString]) ifFalse: [NotAllowed new signal: 'strings only']. args].
  (try value: [p add: 3]) displayNl.
  (try value: [p me add: 3]) displayNl.
  (p add: 'ok') printNl.
  f revoke.
  (try value: [p items]) displayNl.
  '--- tout permis' displayNl.
  box := EdgeBox new.
  m := Edge on: box.
  p := m proxy.
  {Edge kindOf: p items. p me == p. p items size} printNl.
  r := p call: [:x | Edge kindOf: x].
  r printNl.
  (Edge describe: p) displayNl.
  ((Membrane on: box) isKindOf: Edge) printNl.
  '--- références des vats' displayNl.
  v := Vat light: 'bord'.
  r := v refFor: box.
  {Edge kindOf: r. r edgeKind. Edge kindOf: (box eventual items). Edge kindOf: 3. Edge kindOf: nil} printNl.
  v stop
]
