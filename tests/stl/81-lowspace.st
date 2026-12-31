"Alerte de mémoire basse (plan « mémoire », étape 4) : après un cycle, l'occupé de l'ancien tas
 rapporté à sa taille maximale (64 Mo dans les harnais) ; 75 % puis 90 % franchis en montant
 réveillent le veilleur, qui prévient ses abonnés ; au niveau 2 le processus qui a le plus alloué
 reçoit une LowSpaceError ; redescendu sous 60 %, l'alerte est réarmée"
Eval [ | seen keep more r unit max base |
  Processor timeSlice: 0.
  LowSpaceWatcher level printNl.
  LowSpaceWatcher start.
  LowSpaceWatcher isRunning printNl.
  seen := OrderedCollection new.
  LowSpaceWatcher when: [:level :pct | seen add: level -> (pct >= 75)].
  LowSpaceWatcher interrupting: false.
  "chaînes de 400 Ko (rien à marquer dedans : pas d'emballement, étape 5) ; 80 % du maximum
   vivants : niveau 1"
  "(le noyau occupe déjà une part : base; 41 % of the 64 MB once the file manager epic's kernel
   files are in, so the bound is 50: the levels below are computed from base)"
  max := Smalltalk gcStats at: #heapMaxBytes.
  unit := 400024.
  Smalltalk gc.
  base := LowSpaceWatcher occupancy.
  (base between: 1 and: 50) printNl.
  keep := (1 to: max * (80 - base) // 100 // unit) collect: [:i | String new: 400000].
  Smalltalk gc.
  Processor yield.
  seen printNl.
  LowSpaceWatcher level printNl.
  "un cycle de plus au même niveau : pas de nouvelle alerte"
  Smalltalk gc.
  Processor yield.
  seen size printNl.
  "92 % : niveau 2, le processus qui alloue (celui-ci) est interrompu"
  LowSpaceWatcher interrupting: true.
  r := [more := (1 to: max * 12 // 100 // unit) collect: [:i | String new: 400000]. Smalltalk gc. Processor yield. #pasInterrompu]
    on: LowSpaceError do: [:e | e messageText copyFrom: 1 to: 14].
  r printNl.
  seen last printNl.
  "tout rendu : sous 60 %, réarmée"
  keep := nil. more := nil.
  Smalltalk gc.
  LowSpaceWatcher level printNl.
  (LowSpaceWatcher occupancy < 60) printNl.
  keep := (1 to: max * (80 - base) // 100 // unit) collect: [:i | String new: 400000].
  Smalltalk gc.
  Processor yield.
  seen size printNl.
  keep := nil.
  LowSpaceWatcher stop.
  LowSpaceWatcher isRunning printNl
]
