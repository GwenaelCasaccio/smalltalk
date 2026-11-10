"Tranches de temps : préemption à priorité égale, sections non préemptibles, masque par
 processus, processus idle réveillé par une interruption"

Eval [
  | a b p q r r0 |
  Processor timeSlice printNl.
  Processor timeSlice: 20000.

  "deux processus qui ne cèdent jamais la main, et le processus principal qui attend activement :
   sans tranches de temps, cette boucle ne finirait pas"
  a := 0. b := 0.
  p := [[true] whileTrue: [a := a + 1]] fork.
  q := [[true] whileTrue: [b := b + 1]] fork.
  [a < 1000 or: [b < 1000]] whileTrue: [].
  p terminate. q terminate.
  'tous avancent' printNl.

  "withoutInterrupts: = pas de préemption"
  a := 0.
  p := [[true] whileTrue: [a := a + 1]] fork.
  Smalltalk withoutInterrupts: [r0 := a. 1 to: 30000 do: [:i | ]. r := a - r0].
  r printNl.
  [a = 0] whileTrue: [].
  p terminate.
  'préempté ensuite' printNl.

  "terminate attend la fin du déroulement, même si des tranches tombent pendant l'ensure:"
  r := 0.
  p := [[[true] whileTrue: []] ensure: [1 to: 3000 do: [:i | r := r + 1]]] fork.
  (Delay forMilliseconds: 1) wait.
  p terminate.
  r printNl.

  (Processor timeSlice: 0) printNl.
  Processor timeSlice printNl
]

"masque par processus : un processus bloqué en section masquée n'empêche pas les autres de
 recevoir les interruptions"
Eval [
  | log s q |
  log := OrderedCollection new.
  Smalltalk onSignal: Signal usr1 do: [log add: #usr1].
  s := Semaphore new.
  q := [Smalltalk withoutInterrupts: [s wait. log add: #q]] fork.
  Processor yield.
  Smalltalk raiseSignal: Signal usr1.
  1 to: 10 do: [:i | ].
  log asArray printNl.
  s signal.
  Processor yield.
  log asArray printNl.
  Smalltalk removeSignalHandler: Signal usr1
]

"processus idle : le principal attend en section masquée ; l'interruption reçue entre-temps est
 livrée au processus idle, dont le handler réveille le principal"
Eval [
  | s |
  s := Semaphore new.
  Smalltalk onSignal: Signal usr2 do: [s signal].
  Smalltalk withoutInterrupts: [Smalltalk raiseSignal: Signal usr2. s wait].
  'réveillé' printNl.
  Smalltalk removeSignalHandler: Signal usr2
]
