Eval [
  Fs cwd displayNl.
  mkdir named: '/home'.
  mkdir named: '/w'.
  cd to: '/w'.
  mkdir parents: 'x/y'.
  Fs write: 'a' with: 'hello
world'.
  (touch file: 'e') printNl.
  ls printNl.
  ls all size printNl.
  (cat file: 'a') splitLines printNl.
  (cp from: 'a' to: 'x') printNl.
  (mv from: 'x/a' to: 'x/y') printNl.
  cp from: 'x' to: 'z'.
  find printNl.
  (ls select: [:f | f isDirectory]) printNl.
  (rm tree: 'z') printNl.
  (rm path: 'e') printNl.
  (Fs exists: 'e') printNl.
  (env at: 'HOME') printNl.
  (cd to: '~') displayNl.
  (Fs join: '/' with: 'x') printNl.
  (Fs dirname: '/a/b/') printNl.
  (Fs basename: '/a/b/') printNl.
  (sh run: 'echo hi') printNl.
  sh status printNl.
  [ls of: '/nope'] on: FileError do: [:e | e messageText displayNl. e code printNl].
  [cp from: '/w' to: '/w/x'] on: FileError do: [:e | e messageText displayNl].
  "rm met à la corbeille, même un répertoire non vide ; rm forever: supprime pour de bon"
  (rm path: '/w') printNl.
  (Fs exists: '/w') printNl.
  [rm forever: '/nope'] on: FileError do: [:e | e messageText displayNl].
]
Eval [
  ls help displayNl.
  cat help displayNl.
  cat displayNl.
]
