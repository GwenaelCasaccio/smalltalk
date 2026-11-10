"État propre à chaque processus : environnement, redirection du Transcript, résultat des appels
 système ; testé avec des tranches de temps courtes (processus entrelacés)"

Eval [
  | env child done r1 r2 out ok a b |
  "environnement hérité par copie"
  Processor activeProcess environment at: #x put: 1.
  done := Semaphore new.
  [child := Processor activeProcess environment at: #x.
   Processor activeProcess environment at: #x put: 2.
   done signal] fork.
  done wait.
  child printNl.
  (Processor activeProcess environment at: #x) printNl.

  Processor timeSlice: 20000.

  "chaque processus capture sa propre sortie"
  [r1 := Transcript capture: [1 to: 40 do: [:i | Transcript show: 'a']]. done signal] fork.
  [r2 := Transcript capture: [1 to: 40 do: [:i | Transcript show: 'b']]. done signal] fork.
  done wait. done wait.
  (r1 = (String new: 40 withAll: $a)) printNl.
  (r2 = (String new: 40 withAll: $b)) printNl.
  Transcript isRedirected printNl.

  "un processus créé pendant une capture écrit dans la même capture"
  out := Transcript capture: [[Transcript show: 'enfant'. done signal] fork. done wait].
  out printNl.

  "résultat des appels système : chaque processus lit son propre fichier"
  Fs mkdir: '/t'.
  Fs write: '/t/a.txt' with: 'aaa'.
  Fs write: '/t/b.txt' with: 'bbb'.
  ok := true. a := 0. b := 0.
  [1 to: 60 do: [:i | (Fs read: '/t/a.txt') = 'aaa' ifFalse: [ok := false]. a := a + 1]. done signal] fork.
  [1 to: 60 do: [:i | (Fs read: '/t/b.txt') = 'bbb' ifFalse: [ok := false]. b := b + 1]. done signal] fork.
  done wait. done wait.
  ok printNl.
  (a + b) printNl.

  Processor timeSlice: 0
]
