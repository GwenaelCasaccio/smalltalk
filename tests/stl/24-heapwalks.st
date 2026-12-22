"Parcours du tas restants (chantier des primitives longues, étape 6) : recherche d'un objet par
 adresse du miroir Lisp (région de l'adresse seulement, arrêtée au-delà), cycle du GC fini par
 tranches, rythme de la garde mémoire des vats"
Eval [ | a n v |
  "ancien tas (true), jeune (un tableau qui vient d'être alloué), milieu d'un objet, hors du tas"
  n := (Lisp globalNamed: 'st-true') value.
  (Lisp objectAt: n) printNl.
  (Lisp objectAt: n + 8) printNl.
  a := Lisp call: 'array-new' with: 3.
  (Lisp objectAt: a) printNl.
  (Lisp objectAt: a + 8) printNl.
  (Lisp objectAt: 8) printNl.
  (Lisp objectAt: 3) printNl.
  "cycle en cours fini, sans collecte complète de plus"
  (Lisp globalNamed: 'gc-phase') value = 0 ifTrue: [Lisp call: 'gc-start-cycle!'].
  n := Smalltalk gcStats at: #collections.
  Smalltalk finishGcCycle.
  ((Lisp globalNamed: 'gc-phase') value) printNl.
  ((Smalltalk gcStats at: #collections) = n) printNl.
  "sans cycle en cours : rien (pas de collecte mineure non plus)"
  n := Smalltalk gcStats at: #minorCollections.
  Smalltalk finishGcCycle.
  ((Smalltalk gcStats at: #minorCollections) = n) printNl.
  "garde mémoire : jamais plus d'environ 10 % du temps (attente >= 9 fois la dernière mesure)"
  v := Vat light: 'g'.
  v maxMemory: 100000000.
  [Vat lastMemoryCheckMs isNil] whileTrue: [(Delay forMilliseconds: 50) wait].
  (Vat memoryCheckDelayMs >= (9 * Vat lastMemoryCheckMs)) printNl.
  (Vat memoryCheckDelayMs >= Vat memoryCheckMs) printNl.
  ((Vat retainedBytesOf: {v}) first > 0) printNl.
  v stop
]
