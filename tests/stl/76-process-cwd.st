"Répertoire courant propre à chaque processus : chemins relatifs, programmes lancés, héritage"

Eval [
  | done r1 r2 out |
  Fs mkdir: '/p'. Fs mkdir: '/p/a'. Fs mkdir: '/p/b'.
  Fs write: '/p/a/f.txt' with: 'dans a'.
  Fs write: '/p/b/f.txt' with: 'dans b'.

  "normalisation logique"
  '/p/a/../b/./f.txt' primNormalizePath printNl.
  '//p///a/' primNormalizePath printNl.
  '/..' primNormalizePath printNl.
  '/' primNormalizePath printNl.

  Fs chdir: '/p'.
  Fs cwd printNl.
  (Fs read: 'a/f.txt') printNl.
  Fs chdir: 'a/../b'.
  Fs cwd printNl.

  "cd vers un répertoire absent, ou vers un fichier : erreur, cwd inchangé"
  ([Fs chdir: '/nulle/part'] on: FileError do: [:e | #absent]) printNl.
  ([Fs chdir: '/p/a/f.txt'] on: FileError do: [:e | #pasUnRepertoire]) printNl.
  Fs cwd printNl.

  "deux processus, deux répertoires, en parallèle"
  Processor timeSlice: 20000.
  done := Semaphore new.
  [Fs chdir: '/p/a'. 1 to: 20 do: [:i | r1 := Fs read: 'f.txt']. done signal] fork.
  [Fs chdir: '/p/b'. 1 to: 20 do: [:i | r2 := Fs read: 'f.txt']. done signal] fork.
  done wait. done wait.
  Processor timeSlice: 0.
  r1 printNl.
  r2 printNl.
  "le principal n'a pas bougé"
  Fs cwd printNl.

  "les programmes lancés travaillent dans le cwd du processus"
  (run command: 'pwd' args: #()) output printNl.
  [Fs chdir: '/p/a'. out := (run command: 'pwd' args: #()) output. done signal] fork.
  done wait.
  out printNl.

  "un processus hérite du cwd de son créateur"
  [out := Fs cwd. done signal] fork.
  done wait.
  out printNl
]
