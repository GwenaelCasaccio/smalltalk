"Classes par composition, étape 6 : types — local a le type du composant, un nom d'emplacement
 celui de son composant ; les méthodes aplaties sont vérifiées dans leur composant, pas en double."
Component subclass: Store [
  | items |
  initialize [ items := OrderedCollection new ]
  size [ ^3 ]
  name [ ^'store' ]
  bad1 [ ^local size frobnicate ]
  good1 [ ^local name , '!' ]
]
Composite subclass: Basket [
  | label |
  <slot: #store is: #Store>
  label [ ^label ]
  bad2 [ ^store size frobnicate ]
  good2 [ ^store name size + 1 ]
]
Eval [
  (TypeChecker checkClass: Store) do: [:p | p printNl].
  '---' displayNl.
  (TypeChecker checkClass: Basket) do: [:p | p printNl].
  '---' displayNl.
  (TypeChecker checkMethod: 'x [ ^store name foo ]' in: Basket) printNl.
  (TypeChecker checkMethod: 'x [ ^local name foo ]' in: Store) printNl.
  (TypeChecker checkMethod: 'x [ | store | ^store foo ]' in: Basket) printNl.
  (TypeChecker checkMethod: 'x [ ^local foo ]' in: Basket) printNl.
  {Basket new good2. [Basket new bad2] on: MessageNotUnderstood do: [:e | e messageText]} printNl
]
