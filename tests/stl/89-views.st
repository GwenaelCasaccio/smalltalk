"Vues déclarées par pragma (plan des bords et des vues, étape 1) : vues d'une classe, héritage et
 redéfinition, plusieurs vues sur une méthode, vue inconnue, protocole de types, composites ;
 traversée déclarée par la classe (edgeCrossing) et copie champ par champ par le bord"
Object subclass: VuCompte [
  | solde historique |
  VuCompte class >> new [ ^self basicNew init ]
  init [ solde := 0. historique := OrderedCollection new ]
  solde [ <view: #lecteur> ^solde ]
  historique [ <view: #lecteur> ^historique copy ]
  depose: n [ <view: #(#guichet #gerant)> solde := solde + n. historique add: n ]
  retire: n [ <view: #gerant> solde := solde - n. historique add: n negated ]
  ferme [ solde := 0 ]
]
VuCompte subclass: VuCompteBloque [
  "redéfinie sans pragma : retirée de la vue #gerant"
  retire: n [ ^self error: 'bloqué' ]
  "une vue de plus, propre à la sous-classe"
  motif [ <view: #lecteur> ^'saisie' ]
]
Component subclass: VuStock [
  | n |
  initialize [ n := 0 ]
  ajoute [ <view: #caisse> n := n + 1 ]
  total [ <view: #caisse> <view: #lecteur> ^n ]
]
Object subclass: VuPoint [
  | x y |
  VuPoint class >> edgeCrossing [ ^#copy ]
  VuPoint class >> x: ax y: ay [ ^self basicNew setX: ax y: ay ]
  setX: ax y: ay [ x := ax. y := ay ]
  x [ ^x ]
  y [ ^y ]
]
Object subclass: VuSource [
  | p |
  point [ ^p ifNil: [p := VuPoint x: 3 y: Object new] ]
  point: q [ p := q ]
  nom [ ^'source' ]
  liste [ ^{1. 'deux'. #trois. 4/5. Object new} ]
]
Eval [
  | try v c e px q s l |
  try := [:blk | [blk value] on: Error do: [:x | x class name , ' : ' , x messageText]].
  '--- vues d''une classe' displayNl.
  VuCompte viewNames printNl.
  (VuCompte viewSelectors: #lecteur) printNl.
  (VuCompte viewSelectors: #guichet) printNl.
  (VuCompte viewSelectors: #gerant) printNl.
  v := VuCompte viewNamed: #lecteur.
  {v printString. v owner == VuCompte. v name. v includes: #solde. v includes: #depose:} printNl.
  (try value: [VuCompte viewNamed: #inconnue]) displayNl.
  {VuCompte hasView: #gerant. VuCompte hasView: #inconnue} printNl.
  '--- Browser : les vues dans la définition' displayNl.
  VuCompte viewsComment displayNl.
  Object viewsComment printNl.
  ((Browser openIn: (Desktop on: (Screen width: 100 height: 30))) selectClass: VuCompte; definition) displayNl.
  '--- une méthode compilée ensuite : la vue se relit' displayNl.
  VuCompte compile: 'plafond [ <view: #lecteur> ^1000 ]'.
  (VuCompte viewSelectors: #lecteur) printNl.
  VuCompte removeSelector: #plafond.
  (VuCompte viewSelectors: #lecteur) printNl.
  '--- héritage et redéfinition' displayNl.
  VuCompteBloque viewNames printNl.
  (VuCompteBloque viewSelectors: #gerant) printNl.
  (VuCompteBloque viewSelectors: #lecteur) printNl.
  '--- protocole de types' displayNl.
  (VuCompte viewNamed: #lecteur) protocol printString displayNl.
  '--- composite' displayNl.
  c := Composite named: #VuMagasin components: {#stock -> VuStock}.
  c viewNames printNl.
  (c viewSelectors: #caisse) printNl.
  (c viewSelectors: #lecteur) printNl.
  '--- traversée déclarée' displayNl.
  {nil. true. 3. $a. #s. 1.5. 1 bitShift: 70. 'x'. #[1 2]. #(1). 1/3. Object new. VuPoint x: 1 y: 2}
    do: [:o | Transcript show: o class name; show: ' '; show: o class edgeCrossing; cr].
  '--- copie par le bord (champs qui traversent)' displayNl.
  e := Edge on: VuSource new.
  q := e proxy point.
  {q class name. Edge kindOf: q x. Edge kindOf: q y. q x} printNl.
  s := e proxy nom.
  {s. s class name. Edge kindOf: s} printNl.
  l := e proxy liste.
  {l class name. (l copyFrom: 1 to: 4) printString. Edge kindOf: l last} printNl.
  "un objet copié revient de l'autre côté : nouvelle copie, ses champs enveloppés redeviennent les objets"
  px := VuPoint x: 7 y: Object new.
  e proxy point: px.
  {e proxy point x. (e proxy point == px) not} printNl
]
