"Carte des types (outils du bureau) : plages du source avec nom, type et origine (argument,
 inféré, rétréci, variable d'instance, valeur de la session…) ; typeAt: / describeAt: = plage la
 plus étroite (ou juste avant le curseur) ; do-it : variables de la session typées par leur valeur,
 variables affectées sans déclaration suivies comme des temporaires"
Object subclass: TmA [
  | n |
  TmA class >> classTypes [ <ivar: #n type: 'Integer | nil'> ]
  foo: x [ | t s | t := 3. s := x size. [:e | e + t] value: 2. n isNil ifTrue: [^0]. ^t + n ]
  bar: y [ <args: #('String') returns: 'Integer'> | u | <var: #u type: 'Integer | nil'> u := y size. ^u ]
]
Object subclass: TmB [ | free | get [ ^free ] ]
Eval [ | m src at show |
  show := [:map | map spans do: [:sp | sp printNl]. map problems do: [:p | p printNl]].
  src := 'foo: x [ | t s | t := 3. s := x size. [:e | e + t] value: 2. n isNil ifTrue: [^0]. ^t + n ]'.
  m := TypeChecker typeMapOf: src in: TmA.
  show value: m.
  at := [:text | m describeAt: (src indexOfSubstring: text) - 1].
  (at value: 't + n') displayNl.
  (at value: 'n ]') displayNl.
  (at value: 'size') displayNl.
  (m describeAt: (src indexOfSubstring: 'x size') - 1) displayNl.
  "juste après un nom"
  (m describeAt: (src indexOfSubstring: ' := 3') - 1) displayNl.
  (m describeAt: 2) printNl.
  m declarations size printNl.
  (m positionOfLine: 1 byte: 4) printNl.
  "déclarations écrites"
  src := 'bar: y [ <args: #(''String'') returns: ''Integer''> | u | <var: #u type: ''Integer | nil''> u := y size. ^u ]'.
  show value: (TypeChecker typeMapOf: src in: TmA).
  "variable d'instance non annotée"
  show value: (TypeChecker typeMapOf: 'get [ ^free ]' in: TmB).
  "do-it : valeurs de la session"
  show value: (TypeChecker typeMapOfDoIt: 'a := 3. b := a + zz. b printString' receiver: nil values: (Dictionary new at: 'zz' put: 'x'; yourself)).
  show value: (TypeChecker typeMapOfDoIt: 'w size' receiver: nil values: (Dictionary new at: 'w' put: #(1 2); yourself)).
  show value: (TypeChecker typeMapOfDoIt: 'self + 1' receiver: 'texte' values: Dictionary new).
  "syntaxe invalide : aucun plage, le problème"
  show value: (TypeChecker typeMapOf: 'foo [ ^( ]' in: TmA).
  (TypeChecker typeMapOf: 'foo [ ^( ]' in: TmA) spans size printNl.
  (TyType ofValue: nil) printNl. (TyType ofValue: true) printNl. (TyType ofValue: 3) printNl. (TyType ofValue: #a) printNl.
  (TyType ofValue: 'a') printNl. (TyType ofValue: Date) printNl. (TyType ofValue: (OrderedCollection new)) printNl
]
