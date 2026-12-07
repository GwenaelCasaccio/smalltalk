"Travail facturé : une instruction par blocs (copie) avance l'horloge virtuelle en proportion des
 octets traités (64 octets pour une instruction de temps, 100 instructions par µs) ; un Delay est
 donc livré pendant une suite de grosses copies, pas après"
Eval [
  | t0 t1 a b done woke p |
  a := String new: 400000 withAll: $a.
  b := String new: 400000.
  t0 := Delay millisecondClock.
  50 timesRepeat: [b primReplaceFrom: 1 to: a size with: a startingAt: 1].
  t1 := Delay millisecondClock.
  "50 copies de 400 Ko : 312 500 instructions de temps, un peu plus de 3 ms"
  (t1 - t0 between: 3 and: 6) printNl.
  (b = a) printNl.

  done := 0. woke := nil.
  p := [(Delay forMilliseconds: 3) wait. woke := done] newProcess.
  p priority: Processor activePriority + 1.
  p resume.
  "chaque tour : une copie de 400 Ko, environ 0,06 ms virtuelle, très peu d'instructions"
  1 to: 200 do: [:i | b primReplaceFrom: 1 to: a size with: a startingAt: 1. done := i].
  (Delay forMilliseconds: 10) wait.
  "le processus plus prioritaire s'est réveillé au milieu des copies (environ 50 copies pour 3 ms)"
  (woke between: 10 and: 150) printNl
]
