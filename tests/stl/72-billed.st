"Travail facturé : une instruction par blocs (copie) avance l'horloge virtuelle en proportion des
 octets traités (64 octets pour une instruction de temps, 100 instructions par µs) ; un Delay est
 donc livré pendant une suite de grosses copies, pas après. Les boucles mesurées sont des méthodes
 appelées à blanc d'abord : traduites par le JIT des méthodes avant la mesure (une traduction compte
 des millisecondes virtuelles)"
Object subclass: BilledCopies [
  | a b done |
  setUp [ a := String new: 400000 withAll: $a. b := String new: 400000. done := 0 ]
  a [ ^a ]
  b [ ^b ]
  done [ ^done ]
  copies: n [ 1 to: n do: [:i | b primReplaceFrom: 1 to: a size with: a startingAt: 1. done := i] ]
]

Eval [
  | c t0 t1 woke p |
  c := BilledCopies new setUp; yourself.
  2 timesRepeat: [c copies: 1].
  t0 := Delay millisecondClock.
  c copies: 50.
  t1 := Delay millisecondClock.
  "50 copies de 400 Ko : 312 500 instructions de temps, un peu plus de 3 ms"
  (t1 - t0 between: 3 and: 6) printNl.
  (c b = c a) printNl.

  woke := nil.
  p := [(Delay forMilliseconds: 3) wait. woke := c done] newProcess.
  p priority: Processor activePriority + 1.
  p resume.
  "chaque tour : une copie de 400 Ko, environ 0,06 ms virtuelle, très peu d'instructions"
  c copies: 200.
  (Delay forMilliseconds: 10) wait.
  "le processus plus prioritaire s'est réveillé au milieu des copies (environ 50 copies pour 3 ms)"
  (woke between: 10 and: 150) printNl
]
