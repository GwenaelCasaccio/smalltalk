"Repli de shallowCopy (comme 15-gcfallback.st pour basicNew:) : une copie qui ne tient pas, même après
 collecte, donne une erreur ordinaire ; rendre l'original ferait partager l'objet à qui croit avoir une
 copie. Un objet que le runtime ne copie pas (classe, contexte…) reste lui-même. Fichier à part : le
 tableau de 32 Mo change la disposition de l'ancien tas pour la suite"
Eval [ | b |
  "32 Mo dans un tas de 64 au plus : sa copie ne tient pas"
  b := Array new: 4000000.
  ([b shallowCopy == b] on: Error do: [:e | e messageText]) printNl.
  b := nil.
  (Object shallowCopy == Object) printNl.
  "la place rendue, une copie réussit"
  b := Array new: 1000.
  (b shallowCopy ~~ b) printNl
]
