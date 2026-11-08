Eval [
  mkdir named: '/r'. cd to: '/r'.
  touch file: 'a'. touch file: 'b'.
  (ls | (Pipe writeTo: 'out.txt')) printNl.
  (cat file: 'out.txt') printNl.
  ('more' | (Pipe appendTo: 'out.txt')) printNl.
  (cat file: 'out.txt') printNl.
  ((run line: 'echo hello') | (Pipe writeTo: 'o2')) printNl.
  (cat file: 'o2') printNl.
  ((cat file: 'out.txt') | (Pipe grep: 'a') | (Pipe appendTo: 'o2')) printNl.
  (cat file: 'o2') printNl.
  [('x' | (Pipe writeTo: '/nope/f')) printNl] on: FileError do: [:e | e messageText displayNl].
]
