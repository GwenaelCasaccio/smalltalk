Eval [
  | t0 t1 t2 |
  ChangeLog enabled: true. EvalHistory enabled: true. ClassHistoryStore enabled: true.
  t0 := Delay clock.
  Object subclass: #Zork.
  t1 := Delay clock.
  Zork compile: 'hi [ ^#hello ]'.
  t2 := Delay clock.
  {t1 - t0 // 1000. t2 - t1 // 1000. ClassHistoryStore lastProblem. ChangeLog path} printNl
]
