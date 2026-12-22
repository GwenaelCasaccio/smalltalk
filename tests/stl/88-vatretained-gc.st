"Mémoire retenue d'un vat mesurée pendant un cycle du GC incrémental (prim 317,
 st/24-vatsym.lisp) : la mesure finit d'abord le cycle, dont la remarque est une collecte mineure
 qui déplace les objets jeunes ; la frontière (tableau donné à la primitive) doit être lue après.
 Avant la correction, la primitive gardait le tableau dans une variable Lisp à travers la
 collecte : elle lisait l'ancienne copie (objets déjà recopiés, marqués) et la mesure était fausse."
Eval [
  | v base n |
  v := Vat light: 'jeune'.
  base := v retainedBytes.
  (base > 0) printNl.
  "cycle de marquage ouvert, vat et frontière encore jeunes"
  n := 0.
  1 to: 5 do: [:i |
    (Lisp globalNamed: 'gc-phase') value = 0 ifTrue: [Lisp call: 'gc-start-cycle!'].
    ((Lisp globalNamed: 'gc-phase') value) = 1 ifTrue: [n := n + 1].
    (v retainedBytes = base) ifFalse: [('mesure ' , i printString , ' : ' , v retainedBytes printString) displayNl]].
  (n > 0) printNl.
  ((Lisp globalNamed: 'gc-phase') value) printNl.
  (Lisp call: 'heap-verify') printNl.
  (v retainedBytes = base) printNl
]
