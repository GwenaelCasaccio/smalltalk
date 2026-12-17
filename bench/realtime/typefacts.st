"Base de faits des types (épique #258, étape 3) : banc court pour profiler le calcul, sur un paquet
 de taille moyenne (Compilateur-Optimiseur : environ 200 méthodes, 560 analyses, 20 s), la
 préparation (index, sélecteurs ouverts) hors de la mesure ; puis ce que coûte la tenue à jour
 (rien de changé, une méthode changée). Lancer : ./target/release/st bench/realtime/typefacts.st
 (temps réel ; n'écrit aucun fichier). FACTS_PROFILE=1 : le profil du calcul
 (coût propre et arbre, Profiler)."
Eval [
  | f p t0 ms n prof |
  prof := (Fs getenv: 'FACTS_PROFILE') = '1'.
  f := TypeFacts package: 'Compilateur-Optimiseur'.
  t0 := Delay clock.
  prof ifTrue: [p := Profiler spyOn: [f run] period: 10000 counts: false] ifFalse: [f run].
  ms := (Delay clock - t0) // 1000.
  Transcript showCr: 'calcul : ' , ms printString , ' ms, ' , f analyses printString , ' analyses, ' , f methodFacts size printString , ' méthodes'.
  t0 := Delay clock. n := f isStale. ms := (Delay clock - t0) // 1000.
  Transcript showCr: 'isStale : ' , ms printString , ' ms (' , n printString , ')'.
  Optimizer compile: 'zzBenchProbe: x [ ^x + 1 ]'.
  t0 := Delay clock. n := f refresh. ms := (Delay clock - t0) // 1000.
  Transcript showCr: 'refresh après une méthode ajoutée : ' , ms printString , ' ms, ' , n printString , ' analyses'.
  Optimizer removeSelector: #zzBenchProbe:.
  prof ifTrue: [Transcript showCr: (p reportTop: 30 threshold: 2)]
]
