"op CLOCK_HIDE (89) : réservée au runtime (contrôles du GC sous ST_GC_VERIFY, hors du temps
 virtuel) ; un programme ne cache pas son temps : la primitive 134 échoue, repli -38 (ENOSYS)"
Eval [
  | t0 |
  (Fs primSys: 89 a: 'x' b: nil) printNl.
  (Fs sys: 89 a: nil b: nil) printNl.
  t0 := Delay millisecondClock.
  1 to: 300000 do: [:i | i * 2].
  (Delay millisecondClock > t0) printNl.
  ((Fs primSys: 74 a: nil b: nil) > 0) printNl.
]
