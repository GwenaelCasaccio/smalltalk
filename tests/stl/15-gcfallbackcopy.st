"Repli de shallowCopy (comme 15-gcfallback.st pour basicNew:) : une copie qui ne tient pas, même après
 collecte, donne une erreur ordinaire ; rendre l'original ferait partager l'objet à qui croit avoir une
 copie. Un objet que le runtime ne copie pas (classe, contexte…) reste lui-même. Fichier à part : le
 tableau d'une moitié du tas change la disposition de l'ancien tas pour la suite"
Eval [ | b |
  "half of the maximum of the heap (32 MB under 64): its copy does not fit"
  b := Array new: (Smalltalk gcStats at: #heapMaxBytes) // 16.
  ([b shallowCopy == b] on: Error do: [:e | e messageText]) printNl.
  b := nil.
  (Object shallowCopy == Object) printNl.
  "la place rendue, une copie réussit"
  b := Array new: 1000.
  (b shallowCopy ~~ b) printNl
]
