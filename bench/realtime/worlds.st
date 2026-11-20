"Conteneurs : mesures en temps réel (plan des conteneurs en VM, étape 0 = référence).
 Lancer : ./target/release/st --compiler lisp bench/realtime/worlds.st (ne touche à aucun fichier)."
Eval [
  | ms w lm t us ticks p n |
  ms := [:blk :k | | t0 | t0 := Delay clock. k timesRepeat: blk. (Delay clock - t0) // k].
  lm := Smalltalk lispMemory.
  Transcript showCr: 'hôte : mémoire Lisp utilisée ' , (lm at: 1) printString , ' octets, objets vivants ' ,
    (Smalltalk gcStats at: #liveBytes) printString , ' octets'.
  t := Delay clock. w := World new. us := Delay clock - t.
  Transcript showCr: 'World new (16 Mo) : ' , us printString , ' µs, mémoire Lisp prise ' ,
    ((Smalltalk lispMemory at: 1) - (lm at: 1)) printString , ' octets'.
  Transcript showCr: 'resetFrom: nil : ' , (ms value: [w resetFrom: nil] value: 5) printString , ' µs'.
  World template notNil ifTrue: [
    Transcript showCr: 'resetFromTemplate : ' , (ms value: [w resetFromTemplate] value: 5) printString , ' µs'].
  w evaluate: 'Smalltalk at: #Zz put: 1'.
  Transcript showCr: 'evaluate: ''1'' : ' , (ms value: [w evaluate: '1'] value: 200) printString , ' µs (hôte, Compiler evaluate: ''1'' : ' ,
    (ms value: [Compiler evaluate: '1'] value: 200) printString , ' µs)'.
  Transcript showCr: 'at: (entrée, copie, sortie) : ' , (ms value: [w at: 'Zz'] value: 2000) printString , ' µs'.
  "l'hôte avance-t-il pendant que le monde calcule ? (processus de même priorité, tranches de temps actives)"
  ticks := 0.
  p := [[true] whileTrue: [ticks := ticks + 1. Processor yield]] fork.
  Processor yield.
  n := ticks.
  t := Delay clock.
  w evaluate: '| s | s := 0. 1 to: 300000 do: [:i | s := s + i]. s' budget: 100000000.
  us := Delay clock - t.
  Transcript showCr: 'calcul de ' , us printString , ' µs dans le monde : le processus de l''hôte a avancé de ' ,
    (ticks - n) printString , ' tours'.
  t := Delay clock.
  Compiler evaluate: '| s | s := 0. 1 to: 300000 do: [:i | s := s + i]. s'.
  Transcript showCr: 'même calcul dans l''hôte : ' , (Delay clock - t) printString , ' µs'.
  n := ticks.
  t := Delay clock.
  [Delay clock - t < us] whileTrue: [Processor yield].
  Transcript showCr: 'même durée sans monde : ' , (ticks - n) printString , ' tours'.
  p terminate
]
