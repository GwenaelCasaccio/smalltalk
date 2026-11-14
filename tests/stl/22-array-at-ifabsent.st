"Array>>at:ifAbsent: : élément du rang, sinon la valeur du bloc (rang hors bornes, nul, négatif, non
 entier) ; le bloc n'est évalué que si le rang manque ; nil comme élément n'est pas une absence"
Eval [
  | a n |
  a := #(10 20 30).
  (a at: 1 ifAbsent: [#absent]) printNl.
  (a at: 3 ifAbsent: [#absent]) printNl.
  (a at: 0 ifAbsent: [#absent]) printNl.
  (a at: 4 ifAbsent: [#absent]) printNl.
  (a at: -1 ifAbsent: [#absent]) printNl.
  (a at: SmallInteger maxVal ifAbsent: [#absent]) printNl.
  (a at: SmallInteger minVal ifAbsent: [#absent]) printNl.
  (a at: nil ifAbsent: [#absent]) printNl.
  (a at: 'un' ifAbsent: [#absent]) printNl.
  (a at: $a ifAbsent: [#absent]) printNl.
  "tableau vide"
  (#() at: 1 ifAbsent: [#vide]) printNl.
  (Array new at: 0 ifAbsent: [#vide]) printNl.
  "nil comme élément : présent"
  ((Array new: 2) at: 2 ifAbsent: [#absent]) printNl.
  "le bloc n'est évalué qu'en cas d'absence"
  n := 0.
  a at: 2 ifAbsent: [n := n + 1].
  a at: 5 ifAbsent: [n := n + 1].
  n printNl.
  "valeur du bloc rendue telle quelle ; tableau modifié"
  (a at: 9 ifAbsent: [nil]) printNl.
  a := Array new: 3.
  a at: 2 put: #deux.
  (a at: 2 ifAbsent: [0]) printNl.
  ({1. {2. 3}} at: 2 ifAbsent: [0]) printNl.
  "at: garde son erreur"
  ([#(1) at: 2] on: Error do: [:e | #erreur]) printNl
]
