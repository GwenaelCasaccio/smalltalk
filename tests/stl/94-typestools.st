"Typage, étape 7 : intégration. Commande typecheck (class:, method:, file:, source:, on/off,
 aide), TypeReport, Browser (problèmes au Ctrl-S dans la barre d'état sans empêcher la
 compilation, menu « Vérifier les types de la classe », liste des méthodes avec leurs problèmes),
 modèle (checkClasses:in: par les miroirs), annotations relues après une recompilation"
Object subclass: TtShop [
  TtShop class >> classTypes [ <ivar: #stock type: 'Integer'> ]
  | stock |
  price [ <returns: 'Integer'> ^10 ]
  total: n [ <args: #('Integer') returns: 'Integer'> ^self price * n ]
  bad [ ^self price , 'x' ]
]
Eval [
  | r d b scr w ml m model ps |
  ToolJob grace: 100000.
  "--- commande"
  r := typecheck class: TtShop.
  r printNl.
  r shellString displayNl.
  (typecheck class: 'TtShop') size printNl.
  (typecheck method: 'TtShop>>total:') printNl.
  (typecheck method: 'TtShop>>bad') shellString displayNl.
  (typecheck source: 'Object subclass: Q [ f [ ^3 foo ] ]') shellString displayNl.
  Fs write: 'q.st' with: 'Object subclass: Q2 [ g: x [ <args: #(''String'')> ^x + 1 ] ]'.
  (typecheck file: 'q.st') shellString displayNl.
  (Smalltalk includesKey: #Q2) printNl.
  ([typecheck class: 'Zork'] on: RunError do: [:e | e messageText]) printNl.
  ([typecheck method: 'TtShop'] on: RunError do: [:e | e messageText]) printNl.
  ((typecheck helpText indexOfSubstring: '<args:') > 0) printNl.
  "--- annotations relues après une recompilation"
  TtShop compile: 'price [ <returns: ''String''> ^''dix'' ]'.
  TypeEnvironment standard forgetAnnotationsOf: TtShop.
  (typecheck method: 'TtShop>>total:') shellString displayNl.
  TtShop compile: 'price [ <returns: ''Integer''> ^10 ]'.
  TypeEnvironment standard forgetAnnotationsOf: TtShop.
  (typecheck method: 'TtShop>>total:') printNl.
  "une signature déclarée à part revient après l'oubli des annotations"
  TypeEnvironment standard forgetAnnotationsOf: String.
  (TypeEnvironment standard sigFor: #size on: 'String' asType in: TyContext new) printNl.
  "--- Browser"
  scr := Screen width: 120 height: 40.
  d := Desktop on: scr.
  b := Browser openIn: d.
  b selectClass: TtShop.
  b source text: 'twice [ <returns: ''Integer''> ^self price , self price ]'.
  b accept printNl.
  d message printNl.
  b source text: 'thrice [ <returns: ''Integer''> ^self price * 3 ]'.
  b accept printNl.
  d message printNl.
  TtShop new thrice printNl.
  typecheck off.
  b source text: 'quad [ <returns: ''Integer''> ^self price , 4 ]'.
  b accept.
  d message printNl.
  typecheck on.
  ((b menuEntries collect: [:e | e key]) includes: 'Vérifier les types de la classe') printNl.
  ((b menuEntries collect: [:e | e key]) includes: 'Vérifier les types du modèle') printNl.
  b typeCheckClass.
  d message printNl.
  w := d windows last.
  w title printNl.
  "--- modèle (miroirs)"
  model := ModelEnvironment named: 'essai'.
  model base: LiveEnvironment default.
  model load: 'Object subclass: Mx [ a [ <returns: ''Integer''> ^''x'' ] b [ ^self a + 1 ] c [ ^self a , ''y'' ] ]' unit: 'Mx.st'.
  ps := TypeChecker checkClasses: {model classNamed: 'Mx'} in: model.
  (ps collect: [:p | p printString]) printNl.
  (ps first methodMirror) printNl.
  (Smalltalk includesKey: #Mx) printNl.
  b := Browser openIn: d on: model.
  ((b menuEntries collect: [:e | e key]) includes: 'Vérifier les types du modèle') printNl.
  b typeCheckModel.
  d message printNl.
  ToolJob grace: 1000
]
