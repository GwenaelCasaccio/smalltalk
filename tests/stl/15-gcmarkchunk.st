"Marquage d'un gros objet par morceaux (plan « mémoire », étape 8.5) : un tableau ancien de 20 000
 cases (plus d'un morceau de 4 096) dont chaque case désigne un objet que lui seul garde ; les cycles
 le parcourent en plusieurs pas, pendant que le programme écrit dans ses cases (barrière) et alloue :
 rien n'est perdu"
Eval [ | big ok n |
  big := Array new: 20000.
  1 to: big size do: [:i | big at: i put: (Array with: i with: i printString)].
  Smalltalk gc.
  "cycles par pas (Smalltalk gc), écritures pendant le marquage, objets courts alloués entre deux"
  1 to: 3 do: [:round |
    n := 0.
    [n < 200] whileTrue: [
      big at: (n * 97 \\ big size) + 1 put: (Array with: (n * 97 \\ big size) + 1 with: ((n * 97 \\ big size) + 1) printString).
      1 to: 500 do: [:k | Array new: 8].
      n := n + 1].
    Smalltalk gc].
  ok := (1 to: big size) allSatisfy: [:i | ((big at: i) at: 1) = i and: [((big at: i) at: 2) = i printString]].
  ok printNl.
  Smalltalk gcAtOnce.
  ((1 to: big size) allSatisfy: [:i | ((big at: i) at: 2) = i printString]) printNl
]
