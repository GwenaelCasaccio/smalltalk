Eval [
  Fs mkdir: '/f'. Fs mkdir: '/f/d'. Fs mkdir: '/f/d/e'.
  Fs write: '/f/a.st' with: 'hello world'.
  Fs write: '/f/b.txt' with: 'x'.
  Fs write: '/f/d/c.st' with: 'abc'.
  Fs write: '/f/d/e/z.st' with: ''.
  Fs symlink: '/f/d' at: '/f/ld'.
  Fs chdir: '/f'.
  (find from: '.' ) size printNl.
  (find name: '*.st') printNl.
  ((find from: '.' name: 'c*') collect: [:e | e path]) printNl.
  ((find from: '.' type: #dir) collect: [:e | e path]) printNl.
  ((find from: '.' type: #link) collect: [:e | e path]) printNl.
  ((find from: '.' type: #file) size) printNl.
  ((find from: '.' larger: 2) collect: [:e | e name]) printNl.
  ((find from: '.' smaller: 2) collect: [:e | e name]) printNl.
  ((find from: '.' maxDepth: 1) collect: [:e | e path]) printNl.
  ((find from: '.' maxDepth: 0) collect: [:e | e path]) printNl.
  ((find from: '.' name: '*.st' type: #file) collect: [:e | e name]) printNl.
  ((find from: '.' where: [:e | e size = 3]) collect: [:e | e name]) printNl.
  (find from: '.' newer: 'a.st') isEmpty printNl.
  ((find from: '.' name: '*.st') | (Pipe grep: 'd/') | Pipe count) printNl.
  [find from: '.' type: #bogus] on: RunError do: [:e | e messageText displayNl].
  (find removeFrom: '.' name: '*.st') printNl.
  (find name: '*.st') printNl.
  find help displayNl.
]
