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
  ring := OrderedCollection new.
  Smalltalk gc.
  base := (Smalltalk gcStats at: #liveBytes).
  "90 % du maximum vivants : niveau 2 ; chaque cycle rend moins de 10 %. Compté en octets vivants
   après la collecte complète, arrondi au tableau supérieur (au plus 0,6 % de plus) : en
   pourcentage entier arrondi vers le bas, on restait juste sous 90 % selon la taille du noyau"
  keep := (1 to: (max * 90 // 100 - base + unit - 1) // unit) collect: [:i | Array new: 50000].
  Smalltalk gc.
  "complété jusqu'à 90 % de vivants mesurés après la collecte : la base, mesurée avant, pouvait compter
   des déchets que la collecte rend ensuite (selon la taille du noyau et du runtime, sous ST_GC_VERIFY) ;
   avec moins de vivants, chaque cycle rendait plus de 10 % (les déchets accumulés entre deux cycles)
   et l'emballement n'était jamais compté"
  [(Smalltalk gcStats at: #liveBytes) < (max * 90 // 100)] whileTrue: [
    keep := keep , (Array with: (Array new: 50000)).
    Smalltalk gc].
  Processor yield.
  "les niveaux vus (un niveau peut être signalé deux fois : l'occupation est juste au seuil, elle
   repasse dessous puis dessus selon la taille du noyau)"
  seen asSet asArray printNl.
  "Junk of 100 KB in a row (not 400: a fragmented old heap had no free 400 KB block left and the
   spare was taken before the runaway). At the end of the heap each allocation fails for lack of
   room and its fallback collects (Smalltalk gc): the GC takes nearly all the time and gives back
   nearly nothing. Each junk object is held until a minor collection has run after its allocation
   (the count is read after the allocation, which may itself collect): it is then old and only a
   cycle gives it back. A big object that dies young is given back by the minor collection (step
   8.2), which is cheap and frees a lot: no runaway. With a fixed ring of 3 the test depended on
   the rhythm of the minors (the big-young threshold follows the earlier collections, hence the
   kernel size): with rare minors most junk died young and the alert was never raised"
  n := 0.
  [(seen includes: 3) or: [(seen includes: 4) or: [n >= 1600]]] whileFalse: [ | m |
    junk := Array new: 12500.
    m := Smalltalk gcStats at: #minorCollections.
    [ring notEmpty and: [ring first key < m]] whileTrue: [ring removeFirst].
    ring addLast: (Association key: m value: junk).
    junk := nil. n := n + 1. Processor yield].
  "alerte d'emballement (niveau 3) ; ou, sous un GC à petits pas (ST_GC_STEP=200, ST_GC_VERIFY),
   réserve de secours entamée d'abord (niveau 4) : un cycle lent rend tous les déchets accumulés
   pendant lui (plus de 10 % : pas d'emballement compté) et l'ancien tas se remplit entre deux
   cycles, si bien qu'une collecte mineure prend la réserve (gc-minor-room!), selon le rythme du GC
   et les programmes lancés avant. Les deux sont l'alerte attendue : le GC ne collecte plus sans
   fin sans rien dire"
  ((seen includes: 3) or: [seen includes: 4]) printNl.
  (n < 1600) printNl.
  (LowSpaceWatcher level >= 3) printNl.
  "tout rendu : plus d'emballement, sous 60 %"
  keep := nil. junk := nil. ring := nil.
  Smalltalk gc.
  Smalltalk gc.
  LowSpaceWatcher level printNl.
  LowSpaceWatcher stop
]
