"Emballement du GC (plan « mémoire », étape 5) : le tas à sa taille maximale (64 Mo dans les
 harnais), presque plein de vivants ; chaque cycle rend moins de 10 % et le GC prend l'essentiel des
 instructions : niveau 3 signalé au veilleur (« GC overhead limit »), au lieu de collecter sans
 fin sans rien dire ; réarmé quand ce n'est plus le cas"
Eval [ | seen keep junk unit max base n |
  Processor timeSlice: 0.
  LowSpaceWatcher start.
  LowSpaceWatcher interrupting: false.
  seen := OrderedCollection new.
  LowSpaceWatcher when: [:level :pct | seen add: level].
  max := Smalltalk gcStats at: #heapMaxBytes.
  unit := 400016.
  Smalltalk gc.
  base := LowSpaceWatcher occupancy.
  "93 % du maximum vivants : niveau 2"
  keep := (1 to: max * (93 - base) // 100 // unit) collect: [:i | Array new: 50000].
  Smalltalk gc.
  Processor yield.
  seen printNl.
  "des déchets à la suite : le GC tourne sans rien rendre ou presque"
  n := 0.
  [(seen includes: 3) or: [n >= 400]] whileFalse: [junk := Array new: 50000. n := n + 1. Processor yield].
  seen printNl.
  (n < 400) printNl.
  LowSpaceWatcher level printNl.
  "tout rendu : plus d'emballement, sous 60 %"
  keep := nil. junk := nil.
  Smalltalk gc.
  Smalltalk gc.
  LowSpaceWatcher level printNl.
  LowSpaceWatcher stop
]
