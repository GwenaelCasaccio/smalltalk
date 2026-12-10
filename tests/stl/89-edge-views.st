"Bord par vues (plan des bords et des vues, étape 2) : chaque objet qui sort est enveloppé avec les
 vues que sa classe déclare parmi celles du bord ; sans vue : opaque (défaut), refusé ou tout
 permis ; sélecteurs explicites pour une classe sans pragma ; blocs ; valeurs et copies ; retour
 d'un mandataire ; révocation ; describe et protocole ; mandataires compilés (étape 3)"
Object subclass: EvCompte [
  | solde ops agence |
  EvCompte class >> new [ ^self basicNew init ]
  init [ solde := 0. ops := OrderedCollection new. agence := EvAgence new ]
  solde [ <view: #lecteur> ^solde ]
  ops [ <view: #lecteur> ^ops ]
  opsCopie [ <view: #lecteur> ^ops asArray ]
  agence [ <view: #lecteur> ^agence ]
  depose: n [ <view: #guichet> solde := solde + n. ops add: n. ^n ]
  surChaqueOp: aBlock [ <view: #lecteur> ops do: aBlock ]
  plusTard [ <view: #lecteur> ^[:x | solde + x] ]
  meme: x [ <view: #lecteur> ^x == self ]
  echoue [ <view: #lecteur> ^self error: 'en panne' ]
  ajoute: a et: b [ <view: #lecteur> ^a + b ]
  % n [ <view: #lecteur> ^solde \\ n ]
  vider [ solde := 0 ]
]
Object subclass: EvAgence [
  nom [ <view: #lecteur> ^'centre' ]
  fermer [ ^'fermée' ]
]
Eval [
  | try e p a t r o |
  try := [:blk | [blk value] on: Error do: [:x | x class name , ' : ' , x messageText]].
  '--- objet de départ' displayNl.
  e := Edge on: EvCompte new view: #lecteur.
  p := e proxy.
  {Edge kindOf: p. p solde. e views} printNl.
  (try value: [p depose: 5]) displayNl.
  (try value: [p vider]) displayNl.
  (try value: [Edge on: Object new view: #lecteur]) displayNl.
  (Edge describe: p) displayNl.
  e protocol printString displayNl.
  '--- objets qui sortent : leur propre vue' displayNl.
  a := p agence.
  {Edge kindOf: a. a nom} printNl.
  (try value: [a fermer]) displayNl.
  '--- sans vue : opaque' displayNl.
  o := p ops.
  {Edge kindOf: o. o == p ops} printNl.
  (try value: [o add: 99]) displayNl.
  (try value: [o size]) displayNl.
  "opaque, mais repassé de l'autre côté : l'objet lui-même"
  (p meme: p) printNl.
  '--- valeurs et copies' displayNl.
  e := Edge on: EvCompte new views: #(#lecteur #guichet).
  p := e proxy.
  p depose: 2; depose: 3.
  {p opsCopie. Edge kindOf: p opsCopie} printNl.
  '--- blocs' displayNl.
  t := 0.
  p surChaqueOp: [:x | t := t + x].
  t printNl.
  r := p plusTard.
  {Edge kindOf: r. r value: 10} printNl.
  (try value: [r method]) displayNl.
  '--- sinon : refus, ou tout' displayNl.
  e := Edge on: EvCompte new view: #lecteur.
  e otherwise: #refuse.
  (try value: [e proxy ops]) displayNl.
  e := Edge on: EvCompte new view: #lecteur.
  e otherwise: #all.
  (e proxy ops add: 3; size) printNl.
  (try value: [e otherwise: #autre]) displayNl.
  '--- sélecteurs explicites pour une classe sans pragma' displayNl.
  e := Edge on: EvCompte new views: #(#lecteur #guichet).
  e allowing: #(#size #isEmpty) for: OrderedCollection.
  e proxy depose: 4.
  o := e proxy ops.
  {o size. o isEmpty} printNl.
  (try value: [o add: 1]) displayNl.
  (Edge describe: e proxy) displayNl.
  '--- révocation' displayNl.
  r := e proxy plusTard.
  a := e proxy agence.
  e revoke.
  (try value: [r value: 1]) displayNl.
  (try value: [a nom]) displayNl.
  '--- mandataires compilés (étape 3)' displayNl.
  e := Edge on: EvCompte new view: #lecteur.
  p := e proxy.
  "une classe privée par classe et vues, qui se présente comme MembraneRef"
  {p basicClass name. p class name. Edge kindOf: p. p basicClass == (Edge on: EvCompte new view: #lecteur) proxy basicClass} printNl.
  {p ajoute: 2 et: 3. p % 7. p meme: p. (p meme: Object new)} printNl.
  (try value: [p echoue]) displayNl.
  (try value: [p depose: 1]) displayNl.
  "objet qui sort : sa propre vue, compilée aussi ; un objet sans vue reste le mandataire générique"
  {p agence basicClass name. p ops basicClass name. p agence == p agence} printNl.
  "sélecteurs explicites (étape 6) : compilés aussi"
  e := Edge on: EvCompte new views: #(#lecteur).
  e allowing: #(#nom #fermer) for: EvAgence.
  {e proxy basicClass name. e proxy agence basicClass name. e proxy agence fermer} printNl.
  "une vue qui change : la classe se recompile pour les bords suivants"
  EvCompte compile: 'vider [ <view: #lecteur> solde := 0. ^#vide ]'.
  {(Edge on: EvCompte new view: #lecteur) proxy vider} printNl.
  "révocation"
  e := Edge on: EvCompte new view: #lecteur.
  p := e proxy.
  e revoke.
  (try value: [p solde]) displayNl.
  (try value: [p ajoute: 1 et: 2]) displayNl
]
