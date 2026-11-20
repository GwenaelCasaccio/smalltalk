"Profileur : processus (une racine par processus, idle à part), refusé dans un monde"
Object subclass: PWork [
  spin: n [ | s | s := 0. 1 to: n do: [:i | s := s + (i \\ 3)]. ^s ]
]
Eval [ | r done p names w |
  done := Semaphore new.
  r := Profiler spyOn: [
    p := [PWork new spin: 40000. done signal] newProcess.
    p name: 'travail'.
    p resume.
    PWork new spin: 20000.
    done wait.
    (Delay forMilliseconds: 5) wait] period: 2000.
  names := r roots collect: [:n | r nameOf: n key].
  (names first startsWith: '[] in doit') printNl.
  (names includes: '<processus travail>') printNl.
  "le travail du processus est sous sa racine, celui du bloc sous la sienne"
  ((r callsTo: 'PWork>>spin:') = 2) printNl.
  (r roots allSatisfy: [:n | (n total: 2) first > 0]) printNl.
  ((((r roots detect: [:n | (r nameOf: n key) = '<processus travail>']) total: 2) first)
    > (((r roots first) total: 2) first // 4)) printNl.
  "dans un monde scellé : refusé (un monde non scellé est une VM à part : son profileur est à lui)"
  w := World new: 16777216.
  w sealed: true.
  (w evaluate: '[Profiler spyOn: [3 + 4]. #ok] on: Error do: [:e | #refused]') printNl.
  Profiler isRunning printNl ]
