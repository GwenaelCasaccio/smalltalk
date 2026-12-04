"Hash des classes, étape 4 : behaviorHash (sélecteurs triés et sources des méthodes de ce côté,
 empreinte de la superclasse : code hérité compris), classHash (forme et code des deux côtés,
 variables de classe), cache validé par la table des méthodes ; inspecteur"
Object subclass: HbA [ | x | x [ ^x ] x: v [ x := v ] ]
HbA subclass: HbB [ y [ ^2 ] ]
Object subclass: HbOther [ z [ ^3 ] ]

Eval [
  | a b o n ca cb v d f |
  Processor timeSlice: 0.
  a := HbA behaviorHash. b := HbB behaviorHash. o := HbOther behaviorHash. ca := HbA classHash.
  {a size. a = b. a = HbA shapeHash. ca = a} printNl.
  "--- en cache : rien n'est recalculé"
  n := ClassCode computedCount.
  {HbB behaviorHash = b. HbA behaviorHash = a} printNl.
  (ClassCode computedCount - n) printNl.

  "--- une méthode ajoutée : la classe et ses sous-classes changent, pas les autres ni les formes"
  HbA compile: 'w [ ^4 ]'.
  {HbA behaviorHash = a. HbB behaviorHash = b. HbOther behaviorHash = o. HbA shapeHash = HbA shape digest} printNl.
  "retirée : l'empreinte d'avant (elle ne dépend que du code)"
  HbA removeSelector: #w.
  {HbA behaviorHash = a. HbB behaviorHash = b} printNl.
  "même source recompilée : même empreinte ; un commentaire change la source"
  HbA compile: 'x [ ^x ]'.
  (HbA behaviorHash = a) printNl.
  HbA compile: 'x [ "lu" ^x ]'.
  (HbA behaviorHash = a) printNl.
  HbA compile: 'x [ ^x ]'.
  (HbA behaviorHash = a) printNl.
  "méthode d'une sous-classe : seule la sous-classe change"
  HbB compile: 'y [ ^20 ]'.
  {HbA behaviorHash = a. HbB behaviorHash = b} printNl.
  HbB compile: 'y [ ^2 ]'.
  (HbB behaviorHash = b) printNl.

  "--- côté classe : behaviorHash inchangé, classHash change"
  cb := HbA class behaviorHash.
  HbA class compile: 'make [ ^self new x: 1; yourself ]'.
  {HbA behaviorHash = a. HbA class behaviorHash = cb. HbA classHash = ca} printNl.
  HbA class removeSelector: #make.
  {HbA class behaviorHash = cb. HbA classHash = ca} printNl.
  "variables de classe et variables d'instance : classHash change"
  d := [:cvars :ivars | Deployer new defineClass: 'HbA' superclass: 'Object' instVarNames: ivars classVars: cvars].
  d value: {'Count' -> nil} value: #('x').
  {HbA classHash = ca. HbA behaviorHash = a} printNl.
  d value: #() value: #('x').
  (HbA classHash = ca) printNl.
  d value: #() value: #('x' 'k').
  {HbA classHash = ca. HbA behaviorHash = a} printNl.
  d value: #() value: #('x').
  (HbA classHash = ca) printNl.
  "classHash depuis la métaclasse : le même"
  (HbA class classHash = HbA classHash) printNl.

  "--- encodage canonique"
  (ClassCode canonicalBytesOf: HbOther methods: (ClassCode methodsOf: HbOther) parentHash: nil) printNl.
  (ClassCode methodsOf: HbA) printNl.

  "--- vat léger : mêmes empreintes"
  v := Vat light: 'code'.
  ((v run: [{HbB behaviorHash. HbB classHash}]) wait = {HbB behaviorHash. HbB classHash}) printNl.

  "--- inspecteur : deux champs de plus pour une classe"
  f := Inspector new fieldsOf: HbB.
  ((f collect: [:x | x key]) copyFrom: f size - 1 to: f size) printNl.
  ((f last value) = HbB behaviorHash) printNl.
  ((Inspector new fieldsOf: OrderedCollection new) anySatisfy: [:x | x key = 'shapeHash']) printNl.
]
