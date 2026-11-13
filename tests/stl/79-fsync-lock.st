"Durabilité (Fs fsync:, coupure simulée par MemFs) et verrous entre processus (Fs tryLock:exclusive:)"
Eval [
  | a b c got p |
  Fs mkdir: '/db'.
  "rien de synchronisé : la coupure efface le fichier"
  Fs write: '/db/log' with: 'abc'.
  Fs simulateCrash: 0.
  (Fs exists: '/db/log') printNl.
  "contenu et nom synchronisés ; une suite écrite ensuite est coupée"
  Fs write: '/db/log' with: 'abc'.
  Fs fsync: '/db/log'; fsync: '/db'.
  Fs append: '/db/log' with: 'defgh'.
  Fs simulateCrash: 2.
  (Fs read: '/db/log') printNl.
  "remplacement sûr"
  Fs write: '/db/tmp' with: 'neuf'.
  Fs fsync: '/db/tmp'.
  Fs rename: '/db/tmp' to: '/db/log'.
  Fs fsync: '/db'.
  Fs simulateCrash: 0.
  (Fs read: '/db/log') printNl.
  ([Fs fsync: '/absent'] on: FileError do: [:e | e code]) printNl.

  "verrous : partagés ensemble, exclusif seul"
  a := Fs tryLock: '/db/lock' exclusive: false.
  b := Fs tryLock: 'db/lock' exclusive: false.
  a printNl.
  (b notNil and: [b isHeld]) printNl.
  (Fs tryLock: '/db/lock' exclusive: true) printNl.
  a release; release.
  a printNl.
  b release.
  c := Fs tryLock: '/db/lock' exclusive: true.
  (Fs tryLock: '/db/lock' exclusive: false) printNl.
  "attente bornée"
  ([Fs lock: '/db/lock' exclusive: false timeoutMs: 20] on: FileError do: [:e | e messageText]) printNl.
  "un autre processus attend que le verrou soit libéré"
  got := nil.
  p := [got := Fs lock: '/db/lock' exclusive: true timeoutMs: 1000] fork.
  (Delay forMilliseconds: 5) wait.
  got printNl.
  c release.
  [got isNil] whileTrue: [(Delay forMilliseconds: 1) wait].
  got isExclusive printNl.
  got release.
  "withLock:exclusive:do: libère même en cas d'erreur"
  ([Fs withLock: '/db/lock' exclusive: true do: [1 / 0]] on: ZeroDivide do: [:e | #erreur]) printNl.
  (Fs withLock: '/db/lock' exclusive: true do: [#libre]) printNl.
  "la coupure libère les verrous"
  c := Fs tryLock: '/db/lock' exclusive: true.
  Fs simulateCrash: 0.
  (Fs tryLock: '/db/lock' exclusive: true) isHeld printNl
]
