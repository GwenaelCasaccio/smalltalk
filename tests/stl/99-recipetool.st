"Épique #203, étape 8 : l'outil « Constructeur d'images » — recettes livrées, graphe des paquets,
 recette de paquets choisis, vérification, construction dans une VM enfant rangée dans le magasin de
 snapshots, ouverture du snapshot produit ; et les commandes du shell"
Eval [
  | scr d t v lines |
  scr := Screen width: 120 height: 40.
  d := Desktop on: scr.
  ToolJob grace: 100000000.
  t := RecipeTool openIn: d.
  t window title asString printNl.
  (t list items collect: [:r | r name]) printNl.
  t showRecipe: (t list items detect: [:r | r name = 'minimale']).
  lines := t info text splitLines.
  (lines first startsWith: '#(#name ''minimale''') printNl.
  (lines includes: 'Paquets et leurs requis :') printNl.
  ((lines copyFrom: (lines indexOf: 'Paquets et leurs requis :') + 1 to: lines size) collect: [:l | (l indexOf: $() = 0 ifTrue: [l] ifFalse: [l copyFrom: 1 to: (l indexOf: $() - 1]]) asArray printNl.
  '--- paquets choisis' displayNl.
  t usePackages: 'Noyau'.
  t recipe packages printNl.
  t recipe name printNl.
  t usePackages: 'Nulle part'.
  (t info text startsWith: 'Erreur') printNl.
  t usePackages: 'Noyau'.
  '--- vérification' displayNl.
  t check.
  [t isRunning] whileTrue: [Processor yield].
  (t report text splitLines first) displayNl.
  '--- construction' displayNl.
  t heapSize: 33554432.
  t build.
  [t isRunning] whileTrue: [(Delay forMilliseconds: 100) wait].
  t lastId notNil printNl.
  ((t report text splitLines detect: [:l | l startsWith: '  vérification']) notNil) printNl.
  ((t report text splitLines last) startsWith: 'snapshot ') printNl.
  '--- ouverture' displayNl.
  t window focusView: t list.
  d handleEvent: $o value.
  v := d windows detect: [:w | w title startsWith: 'Snapshot '] ifNone: [nil].
  v notNil printNl.
  ((RecipeTool snapshotText: t lastId in: t store) splitLines anySatisfy: [:l | l = 'Vérification : saine']) printNl.
  ((RecipeTool snapshotText: t lastId in: t store) splitLines anySatisfy: [:l | l = '  OrderedCollection']) printNl.
  ((RecipeTool snapshotText: t lastId in: t store) splitLines anySatisfy: [:l | l = '  Desktop']) printNl.
  '--- shell' displayNl.
  Shell command: ':recipes'.
  Shell command: ':check nulle'
]
