"Profileur : un processus échantillonné puis terminé n'est pas gardé en vie par le profil (avant :
 prof-objs, racine du GC, gardait le processus et tout ce que sa pile atteignait — un serveur à
 un processus par connexion remplissait le tas) ; son nom reste dans le rapport"
Object subclass: ProfGcProbe [
  ProfGcProbe class >> spawnHolding: sem into: aWeakBox [
    [ | big x |
      big := Array new: 1000.
      aWeakBox at: 1 put: (WeakRef on: big).
      x := 0.
      1 to: 20000 do: [:k | x := x + (k printString size) + big size].
      sem signal] newProcess name: 'sonde'; resume
  ]
]
Eval [
  | sem box r n |
  Profiler start: 1000 counts: false.
  sem := Semaphore new.
  box := Array new: 1.
  ProfGcProbe spawnHolding: sem into: box.
  sem wait.
  (Delay forMilliseconds: 10) wait.
  "le processus est fini ; son tableau ne doit plus être retenu"
  n := 0.
  [(box at: 1) isAlive and: [n < 5]] whileTrue: [Smalltalk gc. n := n + 1].
  (box at: 1) isAlive printNl.
  r := Profiler stop.
  (r reportString includesSubstring: '<processus sonde>') printNl
]
