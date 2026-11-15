"Inspecteur et types : type déclaré de chaque variable d'instance (classTypes, héritées comprises),
 ⚠ si la valeur ne le respecte pas ; t : type inféré des variables non annotées (union des écritures
 par la classe et ses superclasses, blocs compris) ; détail dans la vue de la valeur"
Object subclass: TiBase [
  | count label |
  TiBase class >> classTypes [ <ivar: #count type: 'Integer'> ]
  setUp [ count := 0. label := 'base' ]
]
TiBase subclass: TiItem [
  | items extra never |
  fill [ items := OrderedCollection new. #(1 2) do: [:e | extra := e] ]
  rename [ label := #sym ]
]
Eval [
  | s d o ins w |
  s := Screen width: 100 height: 26.
  d := Desktop on: s.
  o := TiItem new setUp; fill; yourself.
  ins := Inspector inspect: o in: d.
  ins fields labels do: [:l | l displayNl].
  "valeur qui ne respecte pas le type"
  o instVarAt: 1 put: 'pas un entier'.
  ins refresh.
  (ins fields labels at: 2) displayNl.
  ins fields selection: 2.
  ins showField: ins fields selectedItem.
  ins valueView text displayNl.
  "types inférés (t)"
  ins window focusView: ins fields.
  d handleEvent: 116.
  ins fields labels do: [:l | l displayNl].
  ins fields selection: 4.
  ins showField: ins fields selectedItem.
  ins valueView text displayNl.
  d handleEvent: 116.
  ins fields labels do: [:l | l displayNl].
  "écritures relevées directement"
  w := TypeEnvironment standard inferredIvarTypesOf: TiItem.
  (w keys asSortedCollection: [:a :b | a <= b]) do: [:k | (k , ' : ' , (w at: k) printString) displayNl].
  (TypeEnvironment standard declaredIvarType: 'count' in: TiItem) printNl.
  (TypeEnvironment standard declaredIvarType: 'items' in: TiItem) printNl
]
