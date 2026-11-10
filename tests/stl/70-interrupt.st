"Interruptions : handlers, UserInterrupt au point d'interruption, masque, sortie propre"

Eval [
  | log r |
  Smalltalk enableInterrupts.
  (Signal nameOf: 28) printNl.
  (Signal nameOf: 99) printNl.

  "handler utilisateur ; le calcul interrompu continue intact"
  log := OrderedCollection new.
  Smalltalk onSignal: Signal usr1 do: [:n | log add: n].
  r := 0.
  1 to: 100 do: [:i | i = 50 ifTrue: [Smalltalk raiseSignal: Signal usr1]. r := r + i].
  r printNl.
  log asArray printNl.

  "UserInterrupt levée au point exact de l'interruption"
  r := [| s | s := 0.
        1 to: 1000000 do: [:i | i = 100 ifTrue: [Smalltalk raiseSignal: Signal int]. s := s + 1].
        s]
    on: UserInterrupt do: [:e | e return: e messageText].
  r printNl.

  "les blocs ensure: s'exécutent ; on: Error do: ne l'attrape pas"
  r := [[[[true] whileTrue: [Smalltalk raiseSignal: Signal int]]
          ensure: [log add: #ensure]]
         on: Error do: [:e | #error]]
    on: UserInterrupt do: [:e | #user].
  r printNl.
  log asArray printNl.

  "resume : le calcul reprend"
  r := [| s | s := 0.
        1 to: 10 do: [:i | i = 5 ifTrue: [Smalltalk raiseSignal: Signal int]. s := s + i].
        s]
    on: UserInterrupt do: [:e | e resume: nil].
  r printNl.

  "le déroulement à travers le handler a levé le masque : usr1 est encore livré"
  log := OrderedCollection new.
  Smalltalk raiseSignal: Signal usr1.
  1 to: 3 do: [:i | ].
  log asArray printNl.

  "withoutInterrupts: diffère la livraison"
  Smalltalk onSignal: Signal usr2 do: [log add: #usr2].
  Smalltalk withoutInterrupts: [
    Smalltalk raiseSignal: Signal usr2.
    1 to: 10 do: [:i | ].
    log add: #body].
  1 to: 3 do: [:i | ].
  log asArray printNl.

  "retrait du handler"
  Smalltalk removeSignalHandler: Signal usr1.
  Smalltalk raiseSignal: Signal usr1.
  1 to: 3 do: [:i | ].
  log asArray printNl.
  (Smalltalk signalHandlerAt: Signal usr1) printNl.

  "interruption logicielle sur un vecteur sans signal (0)"
  Smalltalk onSignal: 0 do: [log add: #zero].
  Smalltalk raiseSignal: 0.
  1 to: 3 do: [:i | ].
  log last printNl
]

"SIGTERM : déroule toute la pile (ensure:), puis arrête le chargement"
Eval [
  [Smalltalk raiseSignal: Signal term.
   [true] whileTrue: [].
   'pas atteint' printNl]
    ensure: ['nettoyage' printNl]
]

Eval [ 'pas chargé' printNl ]
