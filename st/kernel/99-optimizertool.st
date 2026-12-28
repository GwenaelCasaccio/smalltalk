"Outil « Optimiseur » du bureau (épique #69, #68) : ce que fait l'optimiseur adaptatif
 (85-optimizer.st), d'après son rapport (Smalltalk optimizer) et ses derniers événements
 (Optimizer events) : méthodes optimisées et l'arbre de chacune (portées inlinées, tirées de la carte
 de la version, gardes de classe de la racine, et ce que la version doit à l'épique #413 : corps par
 classe de self, gardes d'entrée, gardes sur une valeur, sites prouvés par les types), décompte des
 raisons, versions défaites avec leur cause, méthodes
 refusées, épuisées ou en erreur, méthodes notées pour le démarrage à chaud. Le Browser marque d'un
 « (optimisée) » une méthode qui a une version liée."
Object subclass: OptimizerView [
  "texte de l'outil : rapport, puis les événements, groupés"
  OptimizerView class >> text [
    | s events nl |
    nl := String with: (Character value: 10).
    s := WriteStream on: (String new: 2048).
    s print: Optimizer report; nl.
    Optimizer remembered isEmpty ifFalse: [
      s nl; nextPutAll: 'Notées pour le démarrage à chaud : '; print: Optimizer remembered size; nl].
    events := Optimizer events.
    s nl; nextPutAll: 'Versions liées'; nl.
    (events select: [:e | e isOptimization and: [e isLive]]) do: [:e | self printVersion: e on: s].
    s nl; nextPutAll: 'Versions défaites'; nl.
    (events select: [:e | e isOptimization and: [e isLive not]]) do: [:e |
      s nextPutAll: '  '; nextPutAll: e label; nextPutAll: ' : '; nextPutAll: e undoneCause; nl].
    s nl; nextPutAll: 'Raisons (décisions de l''optimiseur, de la plus fréquente)'; nl.
    Optimizer reasons do: [:r | s nextPutAll: '  '; nextPutAll: r key; nextPutAll: ' '; print: r value; nl].
    s nl; nextPutAll: 'Refusées, épuisées, erreurs'; nl.
    (events reject: [:e | e isOptimization]) do: [:e |
      s nextPutAll: '  '; nextPutAll: (self kindLabel: e kind); nextPutAll: ' '; nextPutAll: e label;
        nextPutAll: ' : '; nextPutAll: e detail asString; nl].
    ^s contents
  ]
  OptimizerView class >> kindLabel: aSymbol [
    aSymbol == #refused ifTrue: [^'refusée'].
    aSymbol == #exhausted ifTrue: [^'épuisée'].
    aSymbol == #failed ifTrue: [^'erreur'].
    ^aSymbol asString
  ]
  "note d'une version liée selon la façon dont elle l'a été"
  OptimizerView class >> kindNote: aSymbol [
    aSymbol == #warm ifTrue: [^'  (démarrage à chaud)'].
    aSymbol == #plain ifTrue: [^'  (par l''IR, sans profil)'].
    aSymbol == #intLowered ifTrue: [^'  (méthode récursive, par l''IR, opérations entières)'].
    aSymbol == #image ifTrue: [^'  (gardée par l''image)'].
    aSymbol == #lowered ifTrue: [^'  (abaissée par l''IR, restée chaude)'].
    ^''
  ]
  "une version liée : gardes de la racine, puis l'arbre des portées inlinées (indentées par
   profondeur, avec le pc du site qui les a inlinées)"
  OptimizerView class >> printVersion: e on: s [
    | scopes map ssa |
    s nextPutAll: '  '; nextPutAll: e label; nextPutAll: (self kindNote: e kind); nl.
    "version abaissée par l'IR (épique #437) : sa taille ; le texte de l'IR est dans le Browser
     (Optimiseur > Version abaissée)"
    map := Deoptimizer mapOf: e version.
    ssa := map isNil ifTrue: [nil] ifFalse: [map ssaMethod].
    ssa notNil ifTrue: [
      s nextPutAll: '    IR : '; print: ssa blocks size; nextPutAll: ' bloc(s), '; print: e version bytecodes size;
        nextPutAll: ' octets abaissés'; nl].
    e detail do: [:g |
      s nextPutAll: '    garde au pc '; print: (g at: 1); nextPutAll: ' #'; nextPutAll: (g at: 2);
        nextPutAll: ' : '.
      (g at: 3) do: [:c | s print: c] separatedBy: [s nextPutAll: ', '].
      s nl].
    e shape do: [:t | s nextPutAll: '    '; nextPutAll: t; nl].
    scopes := (Deoptimizer mapOf: e version) ifNil: [#()] ifNotNil: [:m | m scopes].
    2 to: scopes size do: [:i | | sc d p |
      sc := scopes at: i.
      d := 0. p := sc at: 2.
      [p >= 0] whileTrue: [d := d + 1. p := (scopes at: p + 1) at: 2].
      s nextPutAll: (String new: 2 + (2 * d) withAll: $ ); nextPutAll: 'inlinée au pc '; print: (sc at: 3); nextPutAll: ' : ';
        print: (sc at: 1) methodClass; nextPutAll: '>>'; nextPutAll: (sc at: 1) selector; nl]
  ]
]

Application subclass: OptimizerTool [
  | window text timer |
  OptimizerTool class >> appName [ ^'Optimiseur' ]
  OptimizerTool class >> appDescription [ ^'optimiseur adaptatif : versions, arbres inlinés, gardes, désoptimisations, refus' ]
  OptimizerTool class >> appCategory [ ^'Développement' ]
  "O est l'initiale d'« Objets (base) » dans le menu Applications, K, Y et Z celles des outils que
   les tests du bureau enregistrent (tests/tui.rs, tests/stl/68-desktop.st)"
  OptimizerTool class >> appInitial [ ^$Q ]
  OptimizerTool class >> isSingleInstance [ ^true ]
  OptimizerTool class >> defineActions: a [
    super defineActions: a.
    (a name: #refresh label: 'Lire de nouveau' do: [:t | t refresh]) category: 'Optimiseur'
  ]
  OptimizerTool class >> defineKeys: k [
    super defineKeys: k.
    k bind: 'g' to: #refresh
  ]
  OptimizerTool class >> openIn: aDesktop [ ^self launchIn: aDesktop ]
  start [ self openIn: desktop ]
  openIn: aDesktop [
    self attachTo: aDesktop.
    text := TextView new.
    text readOnly: true.
    window := self open: text title: 'Optimiseur'.
    window menuBlock: [self contextMenuEntries].
    self refresh.
    timer := desktop every: 2000 do: [self refresh].
    ^self
  ]
  window [ ^window ]
  text [ ^text ]
  refresh [
    text text: ([OptimizerView text] on: Error do: [:e | 'Rapport refusé ici : ' , e messageText , ' (outil à placer chez l''hôte)']).
    desktop invalidate
  ]
  stopped [ timer isNil ifFalse: [timer cancel] ]
]

Eval [ Application register: OptimizerTool ]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Application Character Deoptimizer Error Object Optimizer String TextView WriteStream"
