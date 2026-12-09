"Emballement du GC (plan « mémoire », étape 5) : le tas à sa taille maximale (64 Mo dans les
 harnais), presque plein de vivants ; chaque cycle rend moins de 10 % et le GC prend l'essentiel des
 instructions : niveau 3 signalé au veilleur (« GC overhead limit »), au lieu de collecter sans
 fin sans rien dire ; réarmé quand ce n'est plus le cas"
Eval [ | seen keep junk unit max base n ring |
  Processor timeSlice: 0.
  LowSpaceWatcher start.
  LowSpaceWatcher interrupting: false.
  seen := OrderedCollection new.
  LowSpaceWatcher when: [:level :pct | seen add: level].
  max := Smalltalk gcStats at: #heapMaxBytes.
  unit := 400016.
  ring := Array new: 3.
  Smalltalk gc.
  base := LowSpaceWatcher occupancy.
  "91 % du maximum vivants (un point au-dessus du seuil : l'occupation de départ est arrondie) :
   niveau 2 ; chaque cycle rend moins de 10 %, sans entamer la réserve de secours (niveau 4, étape
   6 : elle l'est vers 94 %)"
  keep := (1 to: max * (91 - base) // 100 // unit) collect: [:i | Array new: 50000].
  Smalltalk gc.
  Processor yield.
  seen printNl.
  "des déchets de 400 Ko à la suite : au bout du tas, chacun échoue faute de place et son repli
   collecte (Smalltalk gc) ; le GC prend presque tout le temps et ne rend presque rien. Chacun
   survit à sa collecte mineure (dans un anneau d'un tableau ancien) : seul un cycle le rend (un
   gros objet mort jeune est rendu par la mineure, étape 8.2)"
  n := 0.
  [(seen includes: 3) or: [n >= 400]] whileFalse: [
    ring at: n \\ 3 + 1 put: (Array new: 50000). n := n + 1. Processor yield].
  (seen includes: 3) printNl.
  (seen includes: 4) printNl.
  (n < 400) printNl.
  LowSpaceWatcher level printNl.
  "tout rendu : plus d'emballement, sous 60 %"
  keep := nil. junk := nil. ring := nil.
  Smalltalk gc.
  Smalltalk gc.
  LowSpaceWatcher level printNl.
  LowSpaceWatcher stop
]
