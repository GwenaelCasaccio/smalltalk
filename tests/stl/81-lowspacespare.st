"Réserve de secours (plan « mémoire », étape 6) : la fin de la réservation du tas n'est pas prise par
 la croissance ordinaire ; quand plus rien d'autre ne tient (promotion des jeunes), le dernier
 recours l'entame et signale le niveau 4 au veilleur, avant le tas plein ; réarmée sous 60 %"
Eval [ | seen keep spare n |
  Processor timeSlice: 0.
  LowSpaceWatcher start.
  LowSpaceWatcher interrupting: false.
  seen := OrderedCollection new.
  LowSpaceWatcher when: [:level :pct | seen add: level].
  spare := Smalltalk gcStats at: #lowSpaceSpareBytes.
  (spare >= 1048576) printNl.
  "des vivants de 40 Ko (jeunes, promus) jusqu'au niveau 4"
  keep := OrderedCollection new.
  n := 0.
  [(seen includes: 4) or: [n >= 3000]] whileFalse: [keep add: (Array new: 5000). n := n + 1. n \\ 50 = 0 ifTrue: [Processor yield]].
  Processor yield.
  (seen includes: 4) printNl.
  (Smalltalk gcStats at: #lowSpaceSpareBytes) printNl.
  ((Smalltalk gcStats at: #heapBytes) > ((Smalltalk gcStats at: #heapMaxBytes) - spare)) printNl.
  "la place rendue : la réserve est réarmée"
  keep := nil.
  Smalltalk gc.
  Smalltalk gc.
  ((Smalltalk gcStats at: #lowSpaceSpareBytes) = spare) printNl.
  LowSpaceWatcher level printNl.
  "une seconde fois, le tas déjà grandi jusqu'au bout : la réserve est une part de sa place libre"
  seen := OrderedCollection new.
  keep := OrderedCollection new.
  n := 0.
  [(seen includes: 4) or: [n >= 3000]] whileFalse: [keep add: (Array new: 5000). n := n + 1. n \\ 50 = 0 ifTrue: [Processor yield]].
  Processor yield.
  (seen includes: 4) printNl.
  keep := nil.
  Smalltalk gc.
  Smalltalk gc.
  LowSpaceWatcher level printNl.
  LowSpaceWatcher stop
]
