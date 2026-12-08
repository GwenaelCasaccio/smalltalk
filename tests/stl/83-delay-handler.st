"Le handler du timer (Delay handleTimer) est injecté dans le processus qui tourne, souvent idle. S'il
 réveille un processus plus prioritaire, la bascule attend la fin du handler (IRQ_RETURN) : avant,
 elle avait lieu au milieu, handleTimer restait à moitié fait dans idle (qui ne repassait jamais
 tant qu'un processus plus prioritaire tournait), l'échéance suivante n'était plus programmée et
 aucun Delay ne se réveillait plus."
Eval [
  | s count p1 p2 flag |
  Processor timeSlice: 0.
  s := Semaphore new.
  count := 0.
  p1 := [(Delay forMilliseconds: 50) wait.
    [flag isNil and: [count < 200000]] whileTrue: [count := count + 1].
    s signal] newProcess.
  p1 priority: 4.
  p2 := [(Delay forMilliseconds: 60) wait. flag := true] newProcess.
  p2 priority: 5.
  p1 resume. p2 resume.
  s wait.
  flag printNl.
  (count < 200000) printNl
]
