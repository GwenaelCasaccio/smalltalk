"Bords (plan des domaines, étape 1) : facette (non transitive) et membrane (transitive) par la
 même classe Edge ; fuites (self rendu, blocs, exceptions, ==, tables par identité), vérification
 des arguments, révocation, genre d'une référence (Edge kindOf:, edgeKind)"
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
  '--- facette' displayNl.
  box := EdgeBox new.
  f := Edge facet: box allowing: #(#add: #items #me #call: #fail #same:).
  p := f proxy.
  {f isTransitive. f edgeKind. Edge kindOf: p. Edge kindOf: box. p edgeKind} printNl.
  "arguments et résultats passent tels quels (non transitif)"
  o := Object new.
  {(p add: o) == o. box items last == o. p items == box items} printNl.
  "l'objet lui-même rendu : le mandataire, jamais l'objet"
  {p me == p. p me == box} printNl.
  "un bloc reçoit l'objet : non transitif, il le voit (c'est la limite d'une facette)"
  (p call: [:x | x == box]) printNl.
  "l'objet ne reconnaît pas le mandataire comme lui-même"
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
  (p add: 'ok') printNl.
  f revoke.
  (try value: [p items]) displayNl.
  '--- membrane (transitive) par la même classe' displayNl.
  box := EdgeBox new.
  m := Edge on: box allowing: nil transitive: true.
  p := m proxy.
  {m isTransitive. Edge kindOf: p items. p me == p} printNl.
  r := p call: [:x | Edge kindOf: x].
  r printNl.
  (Membrane on: box) isTransitive printNl.
  ((Membrane on: box) isKindOf: Edge) printNl.
  '--- références des vats' displayNl.
  v := Vat light: 'bord'.
  r := v refFor: box.
  {Edge kindOf: r. r edgeKind. Edge kindOf: (box eventual items). Edge kindOf: 3. Edge kindOf: nil} printNl.
  v stop
]
