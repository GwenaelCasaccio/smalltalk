"cd up / cd up: n : remonter d'un ou plusieurs niveaux (logique, arrêt à /)"
Eval [
  Fs mkdir: '/u'. Fs mkdir: '/u/a'. Fs mkdir: '/u/a/b'. Fs mkdir: '/u/a/b/c'.
  cd to: '/u/a/b/c'.
  cd up printNl.
  (cd up: 2) printNl.
  cd to: '/u/a/b/c'.
  (cd up: 10) printNl.
  cd up printNl.
  ([cd up: 0] on: Error do: [:e | e messageText]) printNl.
  ([cd up: 'x'] on: Error do: [:e | e messageText]) printNl.
  Fs cwd printNl.
  (cd help includesSubstring: 'cd up: n') printNl.
  cd to: '/u/a/b/c'.
  cd up up printNl.
  cd to: '/u/a/b/c'.
  (cd up up: 2) printNl.
  cd to: '/u/a/b'.
  (cd up = '/u/a') printNl.
  cd up displayString printNl.
  ((cd to: '/u/a/b') up) printNl.
  ((cd to: '/u') to: 'a') printNl.
  ((cd to: '/u/a') = '/u/a') printNl
]
