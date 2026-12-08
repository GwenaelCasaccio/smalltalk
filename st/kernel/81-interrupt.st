"Noyau : interruptions (signaux POSIX, touche d'interruption, interruptions logicielles).
 La VM livre un vecteur n entre deux bytecodes ; le runtime exécute alors
 `Smalltalk handleInterrupt: n` au-dessus du code interrompu, qui reprend ensuite exactement où il
 était. Le code Smalltalk peut donc être interrompu n'importe où (pas le runtime Lisp ni le GC).
 Un handler s'exécute interruptions masquées (comme un handler de signal POSIX) ; celles qui
 arrivent entre-temps sont livrées à son retour. Numéros : ceux de Linux (`Signal int` = 2…) sur
 toutes les plateformes ; les vecteurs sans signal (0, 4…) ne servent qu'avec `raiseSignal:`."

Object subclass: Signal [
  Signal class >> hup [ ^1 ]
  Signal class >> int [ ^2 ]
  Signal class >> quit [ ^3 ]
  Signal class >> usr1 [ ^10 ]
  Signal class >> usr2 [ ^12 ]
  Signal class >> pipe [ ^13 ]
  Signal class >> alrm [ ^14 ]
  Signal class >> term [ ^15 ]
  Signal class >> chld [ ^17 ]
  Signal class >> cont [ ^18 ]
  Signal class >> tstp [ ^20 ]
  Signal class >> winch [ ^28 ]
  Signal class >> names [
    ^#(#hup 1 #int 2 #quit 3 #usr1 10 #usr2 12 #pipe 13 #alrm 14 #term 15 #chld 17 #cont 18 #tstp 20 #winch 28)
  ]
  "nom du vecteur (#int…) ou nil"
  Signal class >> nameOf: n [
    | a |
    a := self names.
    1 to: a size by: 2 do: [:i | (a at: i + 1) = n ifTrue: [^a at: i]].
    ^nil
  ]
]

Eval [ InterruptHandlers := Array new: 32 ]

"Ctrl-C (ou SIGINT) : levée au point exact où le code a été interrompu. Hérite d'Exception, pas
 d'Error : un `on: Error do:` ne l'attrape pas. Reprenable (`resume` continue le calcul)."
Exception subclass: UserInterrupt [
  Fallback := nil.
  "variables partagées par tous les domaines (étape 6) : le repli des interruptions de l'hôte (bureau)"
  UserInterrupt class >> sharedVariables [ ^#(#Fallback) ]
  "repli : bloc [:e | ] appelé quand l'interruption n'est pas traitée (le bureau affiche un message
   et continue) ; sa valeur est celle de `signal`. Renvoie l'ancien."
  UserInterrupt class >> fallback: aBlock [ | old | old := Fallback. Fallback := aBlock. ^old ]
  description [ ^'Interrupted' ]
  defaultAction [ Fallback isNil ifTrue: [^self primInterrupted]. ^Fallback value: self ]
  primInterrupted [ <primitive: #userInterruptInterrupted> ^nil ]
]

"SIGTERM / SIGHUP : sortie propre. Déroule toute la pile du processus (les blocs ensure:
 s'exécutent : le terminal est restauré) puis arrête le REPL."
Exception subclass: SystemExit [
  description [ ^'Terminated' ]
  isResumable [ ^false ]
  defaultAction [
    | c |
    self primQuit.
    c := self primContext.
    [c sender notNil] whileTrue: [c := c sender].
    ^self unwindTo: c value: nil
  ]
  primQuit [ <primitive: #systemExitQuit> ^nil ]
]


SystemDictionary extend [
  primInterrupt: n enable: aBoolean [ <primitive: #systemDictionaryInterruptEnable> ^self error: 'bad interrupt vector' ]
  primInterruptMask: aBoolean [ <primitive: #objectAtomicMask> ^false ]
  primInterruptKey: anEvent [ <primitive: #systemDictionaryInterruptKey> ^self error: 'bad interrupt key' ]
  primRaise: n [ <primitive: #systemDictionaryRaise> ^self error: 'bad interrupt vector' ]

  "aBlock (sans argument ou avec le n° de vecteur) remplace l'action par défaut du vecteur"
  onSignal: n do: aBlock [
    InterruptHandlers at: n + 1 put: aBlock.
    self primInterrupt: n enable: true
  ]
  removeSignalHandler: n [
    InterruptHandlers at: n + 1 put: nil.
    (self defaultSignals includes: n) ifFalse: [self primInterrupt: n enable: false]
  ]
  signalHandlerAt: n [ ^InterruptHandlers at: n + 1 ]
  "interruption logicielle : livrée entre deux bytecodes, comme un signal"
  raiseSignal: n [ self primRaise: n ]

  "touche qui lève SIGINT (événement de `Terminal readEvent`, nil = aucune) ; renvoie l'ancienne"
  interruptKey: anEvent [ ^self primInterruptKey: anEvent ]
  "évalue aBlock sans être interrompu (les interruptions sont livrées après)"
  withoutInterrupts: aBlock [
    | old |
    old := self primInterruptMask: true.
    ^aBlock ensure: [self primInterruptMask: old]
  ]

  "vecteurs qui ont une action par défaut (activés par `enableInterrupts`, sessions interactives)"
  defaultSignals [ ^{Signal int. Signal term. Signal hup. Signal winch} ]
  enableInterrupts [ self defaultSignals do: [:n | self primInterrupt: n enable: true] ]

  handleInterrupt: n [
    | h |
    h := InterruptHandlers at: n + 1.
    h isNil ifTrue: [^self defaultInterrupt: n].
    ^h numArgs = 0 ifTrue: [h value] ifFalse: [h value: n]
  ]
  defaultInterrupt: n [
    | p |
    p := self interruptedProcess.
    n = Signal int ifTrue: [^p signal: UserInterrupt new].
    (n = Signal term or: [n = Signal hup]) ifTrue: [^p signal: SystemExit new].
    n = Signal winch ifTrue: [^Terminal resized].
    ^nil
  ]
  "processus visé par les actions par défaut : le processus interrompu, ou le principal si
   c'était le processus idle (tout le monde attendait, par exemple une touche)"
  interruptedProcess [
    | p |
    p := Processor activeProcess.
    ^p priority = 0 ifTrue: [Processor mainProcess] ifFalse: [p]
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Exception InterruptHandlers Object Processor SystemDictionary Terminal"
