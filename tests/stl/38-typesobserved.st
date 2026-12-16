"Typage, épique #279, étape 2 : types observés à l'exécution (TypeObserver). Classes des arguments
 notées le temps d'un bloc, variables des objets vivants, méthodes originales remises ensuite,
 plafond de huit classes, union avec les propositions de la base (mode proposition seulement)"
Object subclass: ObsAcct [
  | owner amount |
  obsOwner: x [ owner := x ]
  obsAdd: n [ amount := n ]
  obsBoth: a with: b [ ^a ]
  obsMany: x [ ^x ]
  obsKeep [ ^amount ]
]
Eval [
  | o f a m0 m1 |
  m0 := ObsAcct >> #obsAdd:.
  o := TypeObserver observeClasses: {ObsAcct} during: [
    m1 := ObsAcct >> #obsAdd:.
    a := ObsAcct new.
    a obsOwner: 'Ann'; obsAdd: 3; obsAdd: 4 / 5; obsBoth: #x with: nil.
    {1. 'a'. #b. 2.5. $c. nil. true. 3 / 4. 1 -> 2} do: [:v | a obsMany: v]].
  (m1 == m0) printNl.
  ((ObsAcct >> #obsAdd:) == m0) printNl.
  o observedMethodCount printNl.
  (o typeOfArg: 1 of: ObsAcct >> #obsOwner:) printNl.
  (o typeOfArg: 1 of: ObsAcct >> #obsAdd:) printString size > 0.
  ((o typeOfArg: 1 of: ObsAcct >> #obsAdd:) members collect: [:t | t printString]) asSortedCollection asArray printNl.
  (o typeOfArg: 2 of: ObsAcct >> #obsBoth:with:) printNl.
  (o typeOfArg: 1 of: ObsAcct >> #obsMany:) printNl.
  (o typeOfIvar: 'owner' in: ObsAcct) printNl.
  (o typeOfIvar: 'amount' in: ObsAcct) printNl.
  "mode proposition : réunis aux types vus ; en mode normal, rien"
  f := TypeFacts on: {ObsAcct}.
  f beOptimistic; observed: o; run.
  (f argTypesOf: ObsAcct >> #obsOwner:) printNl.
  (f ivarTypeNamed: 'owner' in: ObsAcct) printNl.
  (f resultOf: ObsAcct >> #obsKeep) printNl.
  f anyOriginReport displayNl.
  f := TypeFacts on: {ObsAcct}.
  f observed: o; run.
  (f argTypesOf: ObsAcct >> #obsOwner:) printNl.
  a printString size > 0
]
