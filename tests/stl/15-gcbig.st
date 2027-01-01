"Gros objets (alloués directement dans l'ancien tas) vite morts : l'ancien tas grandit vers son
 objectif (quatre fois le vivant) au lieu de collecter sans fin dans sa taille de départ (16 Mo dans
 les harnais : 36 collectes complètes ; tas fixe à 64 Mo : 2 ; harness maximum 128 MB)"
Eval [ | s0 s1 a full |
  s0 := Smalltalk gcStats.
  1 to: 400 do: [:i | a := Array new: 50000].
  s1 := Smalltalk gcStats.
  full := (s1 at: #collections) - (s0 at: #collections) - ((s1 at: #minorCollections) - (s0 at: #minorCollections)).
  (full < 10) printNl.
  ((s1 at: #heapBytes) > 16777216) printNl.
  ((s1 at: #heapBytes) <= (s1 at: #heapMaxBytes)) printNl.
  (s1 at: #heapMaxBytes) printNl.
  ((s1 at: #heapGrowths) > 0) printNl
]
