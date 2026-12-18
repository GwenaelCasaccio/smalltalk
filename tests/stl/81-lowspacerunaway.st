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
  base := (Smalltalk gcStats at: #liveBytes).
  "85 % du maximum vivants : niveau 1 ; chaque cycle rend moins de 10 %, loin de la réserve de
   secours (niveau 4, étape 6 : elle l'est vers 94 %). À 90 % (pour voir aussi le niveau 2), les
   déchets alloués pendant les cycles d'un GC à petits pas (ST_GC_STEP=200, ST_GC_VERIFY) entamaient
   la réserve avant que l'emballement soit reconnu, selon la taille du noyau et le cache du JIT des
   méthodes que partagent les programmes d'un lancement. Compté en octets vivants après la collecte
   complète, arrondi au tableau supérieur (au plus 0,6 % de plus)"
  keep := (1 to: (max * 85 // 100 - base + unit - 1) // unit) collect: [:i | Array new: 50000].
  Smalltalk gc.
  Processor yield.
  "les niveaux vus (un niveau peut être signalé deux fois : l'occupation est juste au seuil, elle
   repasse dessous puis dessus selon la taille du noyau)"
  seen asSet asArray printNl.
  "des déchets de 100 Ko à la suite (pas 400 : un ancien tas fragmenté n'avait plus de bloc de
   400 Ko libre et la réserve de secours était prise avant l'emballement, selon la taille du noyau) : au bout du tas, chacun échoue faute de place et son repli
   collecte (Smalltalk gc) ; le GC prend presque tout le temps et ne rend presque rien. Chacun
   survit à sa collecte mineure (dans un anneau d'un tableau ancien) : seul un cycle le rend (un
   gros objet mort jeune est rendu par la mineure, étape 8.2)"
  n := 0.
  [(seen includes: 3) or: [n >= 1600]] whileFalse: [
    ring at: n \\ 3 + 1 put: (Array new: 12500). n := n + 1. Processor yield].
  (seen includes: 3) printNl.
  (seen includes: 4) printNl.
  (n < 1600) printNl.
  LowSpaceWatcher level printNl.
  "tout rendu : plus d'emballement, sous 60 %"
  keep := nil. junk := nil. ring := nil.
  Smalltalk gc.
  Smalltalk gc.
  LowSpaceWatcher level printNl.
  LowSpaceWatcher stop
]
