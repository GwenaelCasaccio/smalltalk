"Hash des classes, étape 1 : cache des empreintes, validé à chaque lecture (variables, nom, format,
 hash de la superclasse) : un changement de forme est vu sans crochet, pour la classe et ses
 sous-classes seulement ; même empreinte depuis un vat léger"
Object subclass: HcA [ | x | ]
HcA subclass: HcB [ | y | ]
HcB subclass: HcC [ ]
Object subclass: HcOther [ | z | ]

Eval [
  | n h c v d |
  Processor timeSlice: 0.
  "--- premier calcul : toute la chaîne (Object compris s'il n'est pas déjà connu)"
  ClassShape resetCache.
  n := ClassShape computedCount.
  h := HcC shapeHash.
  (ClassShape computedCount - n) printNl.
  "--- relecture : rien n'est recalculé"
  n := ClassShape computedCount.
  HcC shapeHash. HcB shapeHash. HcA shapeHash.
  (ClassShape computedCount - n) printNl.
  (ClassShape cacheSize) printNl.
  "--- méthodes : pas de recalcul"
  HcA compile: 'x [ ^x ]'.
  n := ClassShape computedCount.
  HcC shapeHash = h.
  (ClassShape computedCount - n) printNl.
  "--- changement de forme de HcB : HcB et HcC recalculés, pas HcA ni Object"
  d := [:name :sup :ivars | Deployer new defineClass: name superclass: sup instVarNames: ivars classVars: #()].
  d value: 'HcB' value: 'HcA' value: #('y' 'w').
  n := ClassShape computedCount.
  c := HcC shapeHash.
  {c = h. ClassShape computedCount - n} printNl.
  n := ClassShape computedCount.
  HcOther shapeHash. HcA shapeHash.
  (ClassShape computedCount - n) printNl.
  "--- retour à l'ancienne forme : l'ancienne empreinte (le hash ne dépend que de la forme)"
  d value: 'HcB' value: 'HcA' value: #('y').
  (HcC shapeHash = h) printNl.
  "--- changement de superclasse de HcB"
  d value: 'HcB' value: 'HcOther' value: #('y').
  {HcC shapeHash = h. HcC allInstVarNames} printNl.
  d value: 'HcB' value: 'HcA' value: #('y').
  (HcC shapeHash = h) printNl.
  "--- cache vidé : même résultat"
  ClassShape resetCache.
  {ClassShape cacheSize. HcC shapeHash = h} printNl.
  "--- empreinte calculée dans un vat léger : la même"
  v := Vat light: 'hash'.
  ((v run: [HcC shapeHash]) wait = h) printNl.
  ((v run: [ClassShape resetCache. OrderedCollection shapeHash]) wait = OrderedCollection shapeHash) printNl.
  v stop.
]
