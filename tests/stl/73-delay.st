"Delay : réveil dans l'ordre des échéances, attente pendant un calcul, horloge"

Eval [
  | log t0 done r |
  log := OrderedCollection new.
  [(Delay forMilliseconds: 50) wait. log add: #b] fork.
  [(Delay forMilliseconds: 10) wait. log add: #a] fork.
  [(Delay forMilliseconds: 30) wait. log add: #m] fork.
  (Delay forMilliseconds: 100) wait.
  log asArray printNl.

  "tout le monde dort : le temps saute à l'échéance (horloge virtuelle)"
  t0 := Delay millisecondClock.
  (Delay forSeconds: 10) wait.
  (Delay millisecondClock - t0 >= 10000) printNl.

  "échéance atteinte pendant un calcul : le processus plus prioritaire est réveillé au tick"
  done := false.
  [(Delay forMilliseconds: 5) wait. done := true] forkAt: Processor userInterruptPriority.
  r := 0.
  [done] whileFalse: [r := r + 1].
  (r > 0) printNl.

  "Delay de durée nulle, et retour de wait"
  (Delay forMilliseconds: 0) wait printNl.
  (Delay forMilliseconds: 3) printNl.
  DelayQueue isEmpty printNl.
  Processor timeSlice printNl
]

"tranches de temps et Delay ensemble"
Eval [
  | a stop |
  Processor timeSlice: 50000.
  a := 0. stop := false.
  [[stop] whileFalse: [a := a + 1]] fork.
  (Delay forMilliseconds: 20) wait.
  stop := true.
  (a > 0) printNl.
  Processor timeSlice: 0.
  Processor yield.
  DelayQueue isEmpty printNl
]
