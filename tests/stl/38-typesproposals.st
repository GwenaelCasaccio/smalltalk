"Typage, épique #279, étape 4 : validation des propositions (TypeProposals). Chaque déclaration
 proposée est posée dans une copie de l'environnement et retenue seulement si le vérificateur ne
 signale rien de nouveau dans les classes qu'elle touche ; sinon le premier problème nouveau est
 rapporté. Rien n'est écrit dans le code."
Object subclass: PvBox [
  | label count |
  pvLabel: s [ label := s ]
  pvLabel [ ^label ]
  pvCount: n [ count := n ]
  pvTwice: n [ ^n * 2 ]
  pvShout: s [ ^s asUppercase ]
]
"variable initialisée paresseusement, lue par une méthode appelée : le résultat inféré de pvGet:
 dépend du type déclaré de cache (oublié à chaque proposition)"
Object subclass: PvLazy [
  | cache |
  reset [ cache := nil ]
  pvGet: w [ cache isNil ifTrue: [cache := Array new: w]. ^cache ]
  pvUse: w [ ^(self pvGet: w) size ]
]
Object subclass: PvUse [
  run [
    | b |
    b := PvBox new.
    b pvLabel: 'a'; pvCount: 3.
    b pvTwice: 4.
    b pvShout: 'x'.
    PvLazy new reset; pvUse: 3.
    ^b pvLabel size
  ]
]
"hors de l'ensemble analysé : passe un entier, ce que le mode proposition ne voit pas"
Object subclass: PvOther [
  other [ ^PvBox new pvShout: 7 ]
]
Eval [
  | f v before |
  "la proposition de pvShout: (String) est contredite par PvOther>>other, hors de la base"
  f := TypeFacts on: {PvBox. PvUse. PvLazy}.
  f beOptimistic; run.
  v := TypeProposals facts: f.
  v proposals size printNl.
  v validate.
  (v accepted collect: [:a | a at: 1]) asArray printNl.
  (v rejected collect: [:a | a at: 1]) asArray printNl.
  (v rejected collect: [:a | a at: 2]) asArray printNl.
  "les retenues posées ensemble : aucun problème nouveau"
  v togetherProblems size printNl.
  "rien n'est écrit dans le code, ni dans l'environnement standard"
  ((PvBox >> #pvShout:) sourceString includesSubstring: '<') printNl.
  (TypeEnvironment standard declaredIvarType: 'label' in: PvBox) printNl
]
