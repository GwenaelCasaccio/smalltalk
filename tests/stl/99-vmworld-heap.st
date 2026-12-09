"Tas d'un conteneur (plan « mémoire », étape 7) : un conteneur cloné ne grandit pas et ne reprend pas
 la taille que l'ancien tas de l'hôte a atteinte en grandissant ; il repart de la taille de départ
 (16 Mo dans les harnais) ou de deux fois son occupé ; il n'a ni veilleur de mémoire basse ni réserve
 de secours ; ce qui le remplit de vivants le fait mourir (tas plein, ou emballement du GC), l'hôte
 continue"
Eval [ | keep w s host |
  "l'hôte grandit au-delà de sa taille de départ"
  keep := (1 to: 60) collect: [:i | Array new: 50000].
  Smalltalk gc.
  ((Smalltalk gcStats at: #heapBytes) > 33554432) printNl.
  keep := nil.
  Smalltalk gc.
  host := Smalltalk gcStats at: #heapBytes.
  w := VmWorld new.
  s := w evaluate: '| s | s := Smalltalk gcStats. {s at: #heapBytes. s at: #heapMaxBytes. s at: #lowSpaceSpareBytes. LowSpaceWatcher isRunning}'.
  ((s at: 1) = (s at: 2)) printNl.
  ((s at: 1) >= 16777216 and: [(s at: 1) < host]) printNl.
  (s copyFrom: 3 to: 4) printNl.
  ([w evaluate: '| c | c := OrderedCollection new. [c add: (Array new: 1000)] repeat' timeoutMs: 300000] on: Error do: [:e | e messageText]) printNl.
  {w isAlive. w deathReason} printNl.
  (3 + 4) printNl
]
