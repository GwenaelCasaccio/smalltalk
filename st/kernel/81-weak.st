"Références faibles (plan des vats, étape 6) : WeakRef on: objet ne retient pas l'objet ; après
 la collecte qui l'a trouvé mort, value rend nil. Les cellules sont dans la mémoire Lisp, hors du
 tas (15-gc.lisp : mises à jour quand l'objet bouge, vidées quand il meurt ; prims 286-290).
 Une WeakRef dont on n'a plus besoin se libère par release (sa cellule est réutilisée) ; sinon
 elle garde sa cellule (un mot de mémoire Lisp).

 WeakRegistry default add: objet action: [ … ] : le bloc est exécuté (par le processus de
 finalisation, priorité des calculs) après la collecte qui a trouvé l'objet mort ; l'action ne
 doit pas tenir l'objet (sinon il ne meurt jamais). Les collectes sont aux points sûrs : Smalltalk
 gc en force une complète."

Object subclass: WeakRef [
  | cell |
  WeakRef class >> on: anObject [ ^self basicNew setCell: (self primNew: anObject) ]
  WeakRef class >> primNew: anObject [ <primitive: #weakRefNew> ^self error: 'weak cell' ]
  WeakRef class >> primGet: i [ <primitive: #weakRefGet> ^nil ]
  WeakRef class >> primFree: i [ <primitive: #weakRefFree> ^nil ]
  WeakRef class >> primFinalizer: aSemaphore [ <primitive: #weakRefFinalizer> ^nil ]
  "cellules vidées depuis le démarrage"
  WeakRef class >> clearedCount [ <primitive: #weakRefClearedCount> ^0 ]
  setCell: i [ cell := i ]
  "l'objet, ou nil s'il est mort (ou après release)"
  value [ ^cell isNil ifTrue: [nil] ifFalse: [WeakRef primGet: cell] ]
  isAlive [ ^self value notNil ]
  release [ cell isNil ifFalse: [WeakRef primFree: cell. cell := nil] ]
  printOn: aStream [ aStream nextPutAll: 'a WeakRef('; print: self value; nextPut: $) ]
]

Object subclass: WeakRegistry [
  | entries lock |
  Default := nil.
  FinalProc := nil.
  FinalSem := nil.
  "variables partagées par tous les domaines (étape 6) : le registre et le processus de finalisation du système"
  WeakRegistry class >> sharedVariables [ ^#(#Default #FinalProc #FinalSem) ]
  "créé une seule fois : le processus de finalisation le demande aussi (sans masquer, deux registres
   pouvaient naître en même temps, et une inscription allait dans celui qui était perdu)"
  WeakRegistry class >> default [
    Default isNil ifTrue: [Smalltalk withoutInterrupts: [Default isNil ifTrue: [Default := self new]]].
    ^Default
  ]
  WeakRegistry class >> new [ ^self basicNew init ]
  "copie de la VM (VmWorld) ou nouveau démarrage : le processus de finalisation est refait"
  WeakRegistry class >> resetAfterCopy [
    FinalProc := nil. FinalSem := nil. WeakRef primFinalizer: nil.
    (Default notNil and: [Default size > 0]) ifTrue: [self ensureProcess]
  ]
  "refait aussi s'il a été terminé (le framework de tests termine les processus créés pendant un
   test : celui créé par la première inscription l'était, et plus rien n'était finalisé ensuite)"
  WeakRegistry class >> ensureProcess [
    (FinalProc isNil or: [FinalProc isTerminated]) ifFalse: [^self].
    FinalSem := Semaphore new.
    WeakRef primFinalizer: FinalSem.
    FinalProc := [[true] whileTrue: [FinalSem wait. self default finalize]] newProcess.
    FinalProc name: 'finalisation'.
    FinalProc priority: Processor userSchedulingPriority.
    FinalProc resume
  ]
  init [ entries := OrderedCollection new. lock := Semaphore forMutualExclusion ]
  add: anObject action: aBlock [
    WeakRegistry ensureProcess.
    lock critical: [entries add: (Array with: (WeakRef on: anObject) with: aBlock)].
    ^anObject
  ]
  size [ ^lock critical: [entries size] ]
  "actions des objets morts (chacune une fois ; une erreur ne bloque pas les suivantes)"
  finalize [
    | dead |
    "un seul passage (une valeur lue une fois) : avec select: puis reject:, un objet mort entre les
     deux (collecte au milieu) était retiré sans que son action soit exécutée"
    dead := lock critical: [
      | d keep | d := OrderedCollection new. keep := OrderedCollection new.
      entries do: [:e | (e at: 1) value isNil ifTrue: [d add: e] ifFalse: [keep add: e]].
      entries := keep.
      d].
    dead do: [:e | (e at: 1) release. [(e at: 2) value] on: Error do: [:x | nil]]
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Error Object OrderedCollection Processor Semaphore Smalltalk"
