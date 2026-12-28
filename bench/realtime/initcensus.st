"Le nil, étape 0 (épique #280, #495) : recensement de l'initialisation des variables d'instance de
 tout le système (InitCensus, st/kernel/84-typeszinit.st) : par paquet, puis le total ; référence
 des étapes suivantes. INIT_DETAIL=Paquet : aussi les variables nil après la construction de ce
 paquet. Lancer : ./target/release/st bench/realtime/initcensus.st (temps réel, ≈ 20 s ; n'écrit
 aucun fichier)."
Eval [
  | t0 c detail |
  t0 := Delay millisecondClock.
  c := InitCensus system.
  Transcript show: c report.
  Transcript showCr: 'durée : ' , (Delay millisecondClock - t0) printString , ' ms'.
  detail := Fs getenv: 'INIT_DETAIL'.
  (detail isNil or: [detail isEmpty]) ifFalse: [
    c nilAfterConstruction do: [:r | ((r at: 1) category = detail) ifTrue: [
      Transcript showCr: (r at: 1) name , ' ' , (r at: 2) , ' ' , (r at: 3)]]]
]
