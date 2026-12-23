"Objet du noyau compilé après le retrait d'une variable d'instance : le rechargement du démarrage
 (StLoader reloadKernelFile:) ajoute des variables sans en retirer, la classe vivante garde donc la
 variable retirée ; l'objet compile alors les méthodes contre la forme déclarée par la source
 (StLoader reloadedShapeOf:), celle qu'il écrit, pour la classe et ses sous-classes"
Object subclass: KoShape [ | a b c | ]
KoShape subclass: KoSub [ | d | ]
Object subclass: KoOther [ | e | ]
Eval [ | src code before after other |
  src := 'Object subclass: KoShape [ | a c | c [ ^c ] ]
KoShape subclass: KoSub [ d [ ^d ] ]
Object subclass: KoOther [ | e | e [ ^e ] ]'.
  code := [:t | (t splitLines select: [:l | l startsWith: 'code ']) asArray].
  before := code value: (KernelObject new fileText: 'ko.st' source: src).
  "sans rechargement noté : les indices de la classe vivante (c : 2, d : 3)"
  before printNl.
  StLoader noteReloaded: #KoShape ivars: #('a' 'c').
  (StLoader reloadedShapeOf: 'KoShape') printNl.
  (StLoader reloadedShapeOf: #KoSub) printNl.
  after := code value: (KernelObject new fileText: 'ko.st' source: src).
  "forme déclarée : c : 1, d : 2"
  after printNl.
  (before = after) printNl.
  "une classe hors de la chaîne n'a pas de portée"
  (KernelObject new scopeFor: KoShape) first printNl.
  (KernelObject new scopeFor: KoSub) first printNl.
  (KernelObject new scopeFor: KoOther) printNl.
  (KernelObject new scopeFor: KoShape class) printNl
]
